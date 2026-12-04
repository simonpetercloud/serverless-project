#!/usr/bin/env bash
# Prints what went wrong. The pipeline runs this when a test fails, BEFORE it
# destroys the stack, because destroying the stack deletes the logs.
#
# Never prints tokens or claim contents: workflow logs of a public repository
# are public. It only prints error names, causes and Lambda log lines.
set -u

REGION="${AWS_REGION:-us-east-2}"
PREFIX="${NAME_PREFIX:-claims-platform-dev}"

if [ -n "${SM_ARN:-}" ]; then
  echo "===== Workflow executions by status ====="
  aws stepfunctions list-executions --region "$REGION" --state-machine-arn "$SM_ARN" \
    --max-results 100 --query 'executions[].status' --output text 2>&1 | tr '\t' '\n' | sort | uniq -c

  echo
  echo "===== The most recent FAILED executions: which step broke, and why ====="
  for arn in $(aws stepfunctions list-executions --region "$REGION" --state-machine-arn "$SM_ARN" \
    --status-filter FAILED --max-results 3 --query 'executions[].executionArn' --output text 2>/dev/null); do
    echo "--- $arn"
    aws stepfunctions get-execution-history --region "$REGION" --execution-arn "$arn" --output json \
      --query "events[?contains(type,'Failed')].[type, taskFailedEventDetails.error, taskFailedEventDetails.cause]" 2>&1 \
      | cut -c1-1200
  done
fi

for fn in create-claim get-claim extract-text validate-claim; do
  echo
  echo "===== Last 15 minutes of the $fn Lambda log ====="
  aws logs tail "/aws/lambda/${PREFIX}-${fn}" --region "$REGION" --since 15m 2>&1 | tail -n 40 | cut -c1-600
done
exit 0
