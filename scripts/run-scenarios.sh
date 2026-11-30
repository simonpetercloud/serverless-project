#!/usr/bin/env bash
# Runs the Phase 2 test cases end to end against your deployed API.
# Needs: curl, an ID token for a customer user, and scripts/sample-docs (node scripts/make-test-pdfs.mjs).
#
#   export API="https://xxxx.execute-api.us-east-2.amazonaws.com/dev"
#   export TOKEN_A="<id token>"
#   bash scripts/run-scenarios.sh
#
# For each scenario the script does what a real customer would:
#   1. POST /claims with the claim details      -> gets a claimId and an upload URL
#   2. PUT the document to the upload URL       -> this triggers the workflow
#   3. Poll GET /claims/{id} until the status settles
#   4. Compare "status/reason" with what we expected, and print PASS or FAIL
set -u # treat use of an unset variable as an error (catches typos)

# The ":?" form stops the script with a message if the variable is empty.
: "${API:?Set API first}"
: "${TOKEN_A:?Set TOKEN_A first (a customer ID token)}"

# The folder holding the test documents, found relative to this script's location.
DOCS="$(cd "$(dirname "$0")" && pwd)/sample-docs"
[ -f "$DOCS/valid.pdf" ] || { echo "Run: node scripts/make-test-pdfs.mjs"; exit 1; }

PASSED=0
FAILED=0

# Pulls a top-level string field out of a line of JSON, so we don't need jq.
# Example: echo '{"status":"approved"}' | field status   ->   approved
field() { grep -o "\"$1\":\"[^\"]*\"" | head -1 | sed -E 's/^[^:]*:"(.*)"$/\1/'; }

# run <name> <policy> <incident date> <amount> <file> <expected "status/reason">
run() {
  local name="$1" policy="$2" date="$3" amount="$4" file="$5" want="$6"
  local resp claim_id url body status reason got

  # Step 1: create the claim.
  resp=$(curl -s -X POST "$API/claims" \
    -H "Authorization: $TOKEN_A" -H "Content-Type: application/json" \
    -d "{\"fileName\":\"$(basename "$file")\",\"contentType\":\"application/pdf\",\"policyNumber\":\"$policy\",\"incidentDate\":\"$date\",\"amount\":$amount}")
  claim_id=$(echo "$resp" | field claimId)
  url=$(echo "$resp" | field uploadUrl)

  # If creation failed there is nothing to upload, so record a failure and move on.
  if [ -z "$claim_id" ] || [ -z "$url" ]; then
    echo "FAIL  $name -> could not create claim: $resp"
    FAILED=$((FAILED + 1))
    return
  fi

  # Step 2: upload the file. The Content-Type MUST match what we asked for in step 1.
  curl -s -o /dev/null -X PUT -H "Content-Type: application/pdf" --data-binary @"$file" "$url"

  # Step 3: wait for the workflow. Check every 2 seconds, for up to 60 seconds,
  # stopping as soon as the status is something other than "still working".
  status=""
  reason=""
  for _ in $(seq 1 30); do
    sleep 2
    body=$(curl -s "$API/claims/$claim_id" -H "Authorization: $TOKEN_A")
    status=$(echo "$body" | field status)
    reason=$(echo "$body" | field reason)
    case "$status" in
      submitted | processing | "") ;; # not finished yet: keep waiting
      *) break ;; # finished: stop polling
    esac
  done

  # Step 4: compare the outcome with what we expected.
  got="$status/$reason"
  if [ "$got" = "$want" ]; then
    echo "PASS  $name -> $got   (claim $claim_id)"
    PASSED=$((PASSED + 1))
  else
    echo "FAIL  $name -> got '$got', wanted '$want'   (claim $claim_id)"
    FAILED=$((FAILED + 1))
  fi
}

# A random number added to the amounts, so running the script twice doesn't
# trigger the duplicate rule by accident.
R=$((RANDOM % 900 + 100))
AMT=$((250000 + R))

#   name                              policy   incident    amount              file                       expected "status/reason"
run "valid claim"                  POL-1001 2026-06-15 "$AMT"             "$DOCS/valid.pdf"          "approved/all_checks_passed"
# Same details as the previous line, so the second one must be caught as a duplicate.
run "duplicate of the claim above" POL-1001 2026-06-15 "$AMT"             "$DOCS/valid.pdf"          "rejected/duplicate_claim"
# The document has no policy number, so a human should check it.
run "policy number not in file"    POL-1001 2026-06-15 "$((AMT + 1))"     "$DOCS/missing-policy.pdf" "manual_review/policy_number_not_in_document"
# Above the NGN 1,000,000 auto-approve limit.
run "amount over threshold"        POL-1001 2026-06-15 "$((5000000 + R))" "$DOCS/high-value.pdf"     "manual_review/amount_over_threshold"
# POL-9999 isn't in the policies table.
run "unknown policy"               POL-9999 2026-06-15 "$((AMT + 2))"     "$DOCS/unknown-policy.pdf" "rejected/policy_not_found"
# POL-1001 only covers 2026, so a 2025 incident is outside the policy period.
run "incident outside period"      POL-1001 2025-03-01 "$((AMT + 3))"     "$DOCS/outside-policy-period.pdf" "rejected/incident_outside_policy_period"
# POL-2002 ended in 2025, so a 2026 incident is outside its coverage.
run "expired policy"               POL-2002 2026-06-15 "$((AMT + 4))"     "$DOCS/expired-policy.pdf" "rejected/incident_outside_policy_period"
# Textract can't read this one.
run "corrupt file"                 POL-1001 2026-06-15 "$((AMT + 5))"     "$DOCS/corrupt.pdf"        "rejected/document_unreadable"

echo
echo "Passed: $PASSED   Failed: $FAILED"
[ "$FAILED" -eq 0 ] # the script's exit code is 0 only if every scenario passed
