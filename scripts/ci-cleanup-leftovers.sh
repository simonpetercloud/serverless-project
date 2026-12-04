#!/usr/bin/env bash
# Destroys pipeline stacks that were left behind by failed or cancelled runs.
#
#   bash scripts/ci-cleanup-leftovers.sh                  every leftover from earlier pipeline runs
#   bash scripts/ci-cleanup-leftovers.sh <state-bucket>   exactly one stack, named by its state bucket
#                                                         (for example the old, permanent
#                                                         claims-platform-tfstate-<account-id>)
#
# A "stack" is the main project (infra/) plus the bucket holding its Terraform
# state. For each one the script:
#   1. empties the stack's uploads bucket (so the destroy cannot fail on files)
#   2. runs terraform destroy on infra/, using that state
#   3. empties and deletes the state bucket
#
# SAFETY: step 3 happens ONLY if step 2 succeeded. If the destroy fails, the
# state bucket is kept, because it is the only record of what still exists.
# A stack that fails does not stop the others; the script reports every failure
# at the end and exits with an error.
#
# Needs: AWS credentials, terraform, jq, and services/dist built (Terraform
# zips the Lambda bundles while it plans, even for a destroy).
#
# NOTE for anyone editing this file: every step below ends with "|| return 1"
# instead of relying on "set -e". Bash switches "set -e" off inside a function
# that is called from an "if", which would let a failed destroy fall through to
# the step that deletes the state bucket.
set -uo pipefail

PROJECT="${PROJECT_NAME:-claims-platform}"
ENVIRONMENT="${ENVIRONMENT_NAME:-dev}"
REGION="${AWS_REGION:-us-east-2}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

ACCOUNT="$(aws sts get-caller-identity --query Account --output text)" || exit 1
BASE="${PROJECT}-tfstate-${ACCOUNT}" # every state bucket of this project starts with this

# Deletes EVERYTHING in a bucket: files, old versions and delete markers.
empty_bucket() { # <bucket>
  local bucket="$1" listing count
  local batch="${TMPDIR:-/tmp}/ci-delete-batch.json"
  while :; do
    listing="$(aws s3api list-object-versions --bucket "$bucket" --max-items 1000 --output json)" || return 1
    count="$(echo "$listing" | jq '[.Versions[]?, .DeleteMarkers[]?] | length')" || return 1
    if [ "$count" -eq 0 ]; then return 0; fi
    echo "$listing" \
      | jq '{Objects: ([.Versions[]?, .DeleteMarkers[]?] | map({Key: .Key, VersionId: .VersionId})), Quiet: true}' \
      > "$batch" || return 1
    aws s3api delete-objects --bucket "$bucket" --delete "file://$batch" > /dev/null || return 1
  done
}

# Removes one stack. Returns 1 as soon as anything fails, WITHOUT deleting the state bucket.
remove_stack() { # <state bucket>
  local bucket="$1" suffix uploads
  suffix="${bucket#"$BASE"}" # "" for the old permanent bucket, or "-<runId>-<attempt>"
  uploads="${PROJECT}-${ENVIRONMENT}-uploads-${ACCOUNT}${suffix}" # the same stack's uploads bucket

  if aws s3api head-bucket --bucket "$uploads" 2> /dev/null; then
    echo "Emptying $uploads"
    empty_bucket "$uploads" || return 1
  fi

  terraform -chdir="$ROOT/infra" init -reconfigure -input=false -backend-config="bucket=$bucket" || return 1
  terraform -chdir="$ROOT/infra" destroy -auto-approve -input=false || return 1

  echo "Destroy finished. Deleting the state bucket $bucket"
  empty_bucket "$bucket" || return 1
  aws s3api delete-bucket --bucket "$bucket" --region "$REGION" || return 1
}

# Which stacks to remove?
BUCKETS=""
if [ "$#" -ge 1 ] && [ -n "${1:-}" ]; then
  BUCKETS="$1" # one explicit bucket
else
  # Only buckets that look like "<base>-<runId>-<attempt>", the names the pipeline
  # creates. A bucket you made by hand, such as "<base>-local", is never touched
  # automatically.
  LISTED="$(aws s3api list-buckets --query "Buckets[?starts_with(Name, '${BASE}-')].Name" --output text)" || exit 1
  for candidate in $LISTED; do
    if [[ "$candidate" =~ ^${BASE}-[0-9]+-[0-9]+$ ]]; then BUCKETS="$BUCKETS $candidate"; fi
  done
fi

if [ -z "${BUCKETS// /}" ]; then
  echo "No leftover stacks found. Nothing to clean up."
  exit 0
fi

# Refuse anything that is not a state bucket of this project in this account,
# before touching anything at all.
for BUCKET in $BUCKETS; do
  case "$BUCKET" in
    "$BASE" | "$BASE"-*) ;;
    *)
      echo "Refusing to touch '$BUCKET': it is not a state bucket of this project and account."
      exit 1
      ;;
  esac
done

FAILURES=""
for BUCKET in $BUCKETS; do
  echo "::group::Removing the stack whose state is in $BUCKET"
  if remove_stack "$BUCKET"; then
    echo "Removed."
  else
    echo "::error::Could not fully remove the stack in $BUCKET. Its state bucket was kept."
    FAILURES="$FAILURES $BUCKET"
  fi
  echo "::endgroup::"
done

if [ -n "${FAILURES// /}" ]; then
  echo "These stacks could NOT be removed (their state buckets still exist):$FAILURES"
  exit 1
fi
echo "Clean-up finished."
