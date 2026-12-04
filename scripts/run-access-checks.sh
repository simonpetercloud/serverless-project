#!/usr/bin/env bash
# Access-control checks against the deployed API. These prove WHO may do WHAT:
# the unit tests check this logic in isolation, and this script checks it
# end to end through API Gateway and Cognito.
#
# Needs: API, TOKEN_A (a customer), TOKEN_B (a different customer),
#        TOKEN_C (an adjuster). scripts/ci-login.sh creates all of them.
#
#   bash scripts/run-access-checks.sh
set -u

: "${API:?Set API first}"
: "${TOKEN_A:?Set TOKEN_A first}"
: "${TOKEN_B:?Set TOKEN_B first}"
: "${TOKEN_C:?Set TOKEN_C first}"

PASSED=0
FAILED=0
BODY_FILE="$(mktemp)"
trap 'rm -f "$BODY_FILE"' EXIT

# Pulls a top-level string field out of a line of JSON, so we don't need jq.
field() { grep -o "\"$1\":\"[^\"]*\"" | head -1 | sed -E 's/^[^:]*:"(.*)"$/\1/'; }

# call <token or ""> <METHOD> <path> [json body]  ->  sets CODE and BODY
call() {
  local token="$1" method="$2" path="$3" data="${4:-}"
  local args=(-s -o "$BODY_FILE" -w '%{http_code}' -X "$method" "$API$path")
  [ -n "$token" ] && args+=(-H "Authorization: $token")
  [ -n "$data" ] && args+=(-H "Content-Type: application/json" -d "$data")
  CODE="$(curl "${args[@]}")"
  BODY="$(cat "$BODY_FILE")"
}

# expect <name> <wanted HTTP status>
expect() {
  if [ "$CODE" = "$2" ]; then
    echo "PASS  $1 -> HTTP $CODE"
    PASSED=$((PASSED + 1))
  else
    echo "FAIL  $1 -> HTTP $CODE, wanted $2   ${BODY:0:200}"
    FAILED=$((FAILED + 1))
  fi
}

# expect_text <name> <yes|no> <text>: does the last response body contain the text?
expect_text() {
  local found="no"
  case "$BODY" in *"$3"*) found="yes" ;; esac
  if [ "$found" = "$2" ]; then
    echo "PASS  $1"
    PASSED=$((PASSED + 1))
  else
    echo "FAIL  $1   ${BODY:0:200}"
    FAILED=$((FAILED + 1))
  fi
}

# A claim body that passes validation. The file is never uploaded here, so the
# claim just stays "submitted"; these checks are about access, not the workflow.
VALID='{"fileName":"report.pdf","contentType":"application/pdf","policyNumber":"POL-1001","incidentDate":"2026-02-01","amount":150000}'

# --- Not logged in ---
call "" POST /claims "$VALID"
expect "no token: POST /claims is refused" 401
call "" GET /claims/anything
expect "no token: GET /claims/{id} is refused" 401

# --- Bad input from a logged-in customer ---
call "$TOKEN_A" POST /claims '{"fileName":"a.pdf","contentType":"application/pdf"}'
expect "missing claim details are rejected" 400

# --- A customer creates a claim ---
call "$TOKEN_A" POST /claims "$VALID"
expect "customer A creates a claim" 201
CLAIM_ID="$(echo "$BODY" | field claimId)"
if [ -z "$CLAIM_ID" ]; then
  echo "FAIL  no claimId in the response, so the ownership checks cannot run"
  FAILED=$((FAILED + 1))
else
  call "$TOKEN_A" GET "/claims/$CLAIM_ID"
  expect "customer A reads their own claim" 200
  expect_text "the response says the claim is submitted" yes '"status":"submitted"'
  expect_text "the response does not leak the owner's ID" no 'customerId'

  call "$TOKEN_B" GET "/claims/$CLAIM_ID"
  expect "customer B cannot read A's claim (404, not 403)" 404

  call "$TOKEN_C" GET "/claims/$CLAIM_ID"
  expect "an adjuster can read any claim" 200
fi

# --- A claim that does not exist ---
call "$TOKEN_A" GET /claims/does-not-exist
expect "an unknown claim ID is a 404" 404

echo
echo "Passed: $PASSED   Failed: $FAILED"
[ "$FAILED" -eq 0 ] # the exit code is 0 only if every check passed
