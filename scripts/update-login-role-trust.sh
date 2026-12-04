#!/usr/bin/env bash
# One-time: lets the pipeline log in to AWS from this repository's branches, by
# ADDING the repository to the trust policy of your existing GitHub login role.
#
# The role is shared by your projects, so this script only ever ADDS entries. It
# never removes or replaces anything. Other projects keep working. If the role
# already allows this repository (for example through a wildcard), it changes
# nothing at all. Before it changes anything it saves a backup of the old policy
# in your home folder.
#
#   bash scripts/update-login-role-trust.sh                 add the main and master branches
#   bash scripts/update-login-role-trust.sh master          add only master
#   DRY_RUN=1 bash scripts/update-login-role-trust.sh       show what would change, change nothing
#
# Optional overrides: ROLE_NAME (default gitaction-terraform-oidc) and
# REPO_PATH (default simonpetercloud/serverless-project).
#
# Needs: the AWS CLI logged in with a user that can edit IAM roles, and Node.
set -euo pipefail

ROLE="${ROLE_NAME:-gitaction-terraform-oidc}"
REPO="${REPO_PATH:-simonpetercloud/serverless-project}"

BRANCHES=("$@")
if [ "${#BRANCHES[@]}" -eq 0 ]; then BRANCHES=(main master); fi

# Work from the repo root and use relative file names. Windows programs such as
# the AWS CLI cannot read Git Bash's /tmp-style paths, but they read these.
cd "$(dirname "$0")/.."
CURRENT="./.trust-current.json"
UPDATED="./.trust-updated.json"
trap 'rm -f "$CURRENT" "$UPDATED"' EXIT

SUBJECTS=()
for branch in "${BRANCHES[@]}"; do
  SUBJECTS+=("repo:${REPO}:ref:refs/heads/${branch}")
done

echo "Role:      $ROLE"
echo "Repo:      $REPO"
echo "Branches:  ${BRANCHES[*]}"
echo

if ! aws iam get-role --role-name "$ROLE" --query Role.AssumeRolePolicyDocument --output json > "$CURRENT"; then
  echo
  echo "Could not read the role '$ROLE'. Either the name is different or this AWS user may not read it."
  echo "To find the right name:   aws iam list-roles --query 'Roles[].RoleName' --output text"
  echo "Then run it again:        ROLE_NAME=<that name> bash scripts/update-login-role-trust.sh"
  exit 1
fi

echo "Trust policy BEFORE:"
cat "$CURRENT"
echo

# Work out what is missing. Exit code 10 means "already allowed".
set +e
node scripts/merge-trust-policy.mjs "$CURRENT" "$UPDATED" "${SUBJECTS[@]}"
STATUS=$?
set -e

if [ "$STATUS" -eq 10 ]; then
  echo
  echo "The role already allows this repository. Your AWS_ROLE_ARN secret should be:"
  aws iam get-role --role-name "$ROLE" --query Role.Arn --output text
  exit 0
fi
if [ "$STATUS" -ne 0 ]; then exit 1; fi

if [ -n "${DRY_RUN:-}" ]; then
  echo
  echo "DRY RUN: nothing was changed. This is the policy the role WOULD get:"
  cat "$UPDATED"
  exit 0
fi

BACKUP="${HOME:-.}/${ROLE}-trust-policy-backup-$(date +%Y%m%d-%H%M%S).json"
cp "$CURRENT" "$BACKUP"
echo
echo "Backup of the old policy saved to: $BACKUP"

aws iam update-assume-role-policy --role-name "$ROLE" --policy-document "file://$UPDATED"

echo
echo "Trust policy AFTER:"
aws iam get-role --role-name "$ROLE" --query Role.AssumeRolePolicyDocument --output json
echo
echo "Done. Your AWS_ROLE_ARN secret in GitHub should be:"
aws iam get-role --role-name "$ROLE" --query Role.Arn --output text
