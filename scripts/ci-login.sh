#!/usr/bin/env bash
# Creates three throwaway Cognito users in the deployed user pool and logs them in:
#
#   TOKEN_A  customer A   (owns the test claims)
#   TOKEN_B  customer B   (must NOT be able to see A's claims)
#   TOKEN_C  an adjuster  (may see any claim)
#
# Needs: POOL_ID and CLIENT_ID (from the terraform outputs), plus AWS credentials.
#
# In the pipeline the tokens are written to $GITHUB_ENV (and masked in the logs),
# so the later steps can use them. By hand, the script prints "export" lines:
#
#   eval "$(bash scripts/ci-login.sh)"
#
# The users are created by an administrator, so no confirmation email is needed
# and none is sent. They die with the user pool when the stack is destroyed.
set -euo pipefail

: "${POOL_ID:?Set POOL_ID (terraform -chdir=infra output -raw user_pool_id)}"
: "${CLIENT_ID:?Set CLIENT_ID (terraform -chdir=infra output -raw user_pool_client_id)}"
REGION="${AWS_REGION:-us-east-2}"

# A random password that meets the pool's rules (12+ characters with upper case,
# lower case, a number and a symbol): 24 random hex characters plus "Aa1!".
PASSWORD="$(openssl rand -hex 12)Aa1!"

# In GitHub Actions, "::add-mask::" tells the runner to hide a value in all logs.
mask() {
  if [ -n "${GITHUB_ENV:-}" ]; then echo "::add-mask::$1"; fi
}

# Hand a value to the later steps of the job.
export_var() { # <NAME> <value>
  mask "$2"
  if [ -n "${GITHUB_ENV:-}" ]; then
    echo "$1=$2" >> "$GITHUB_ENV"
  else
    echo "export $1='$2'"
  fi
}

mask "$PASSWORD"

# make_user <email> <group>  ->  prints that user's ID token
make_user() {
  local email="$1" group="$2"

  # Create the user with a verified email and no email sent.
  aws cognito-idp admin-create-user --region "$REGION" --user-pool-id "$POOL_ID" \
    --username "$email" --message-action SUPPRESS \
    --user-attributes "Name=email,Value=$email" "Name=email_verified,Value=true" > /dev/null

  # Set a permanent password, so the user is not forced to change it at first login.
  aws cognito-idp admin-set-user-password --region "$REGION" --user-pool-id "$POOL_ID" \
    --username "$email" --password "$PASSWORD" --permanent > /dev/null

  # Join the group BEFORE logging in: a user's groups are baked into their token
  # at login, so a token issued earlier would not contain the group.
  aws cognito-idp admin-add-user-to-group --region "$REGION" --user-pool-id "$POOL_ID" \
    --username "$email" --group-name "$group" > /dev/null

  # Log in. The API needs the ID token (not the access token).
  aws cognito-idp initiate-auth --region "$REGION" --auth-flow USER_PASSWORD_AUTH \
    --client-id "$CLIENT_ID" --auth-parameters "USERNAME=$email,PASSWORD=$PASSWORD" \
    --query 'AuthenticationResult.IdToken' --output text
}

export_var TOKEN_A "$(make_user ci-customer-a@example.com customer)"
export_var TOKEN_B "$(make_user ci-customer-b@example.com customer)"
export_var TOKEN_C "$(make_user ci-adjuster@example.com adjuster)"
