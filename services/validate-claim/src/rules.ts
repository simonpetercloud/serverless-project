// The business rules for deciding a claim. This file is PURE LOGIC: it doesn't
// touch AWS, so it is easy to read and to unit test. The handler fetches the
// data and passes it in.

import type { Claim, Policy } from "../../shared/types";

// What the workflow gets back.
export interface Decision {
  decision: "approved" | "manual_review" | "rejected";
  reason: string; // a short machine-readable code, e.g. "duplicate_claim"
}

// Everything the rules need to make a decision.
export interface RuleInput {
  claim: Claim;
  policy: Policy | undefined; // undefined = no such policy exists
  isDuplicate: boolean; // true if the customer already submitted the same claim
  documentLines: string[]; // the text Textract read from the uploaded file
  autoApproveLimit: number; // claims above this amount need a human
}

// Reduces text to just upper-case letters and digits, so that
// "Pol 1001", "pol-1001" and "POL1001" all compare as equal.
export function normalize(text: string): string {
  return text.toUpperCase().replace(/[^A-Z0-9]/g, "");
}

// The order matters. The first rule that matches wins:
//   hard failures REJECT the claim,
//   doubts send it to a human (MANUAL REVIEW),
//   otherwise it is APPROVED.
export function evaluateClaim(input: RuleInput): Decision {
  const { claim, policy, isDuplicate, documentLines, autoApproveLimit } = input;

  // Rule 1: the policy must exist.
  if (!policy) return { decision: "rejected", reason: "policy_not_found" };

  // Rule 2: the incident must fall inside the policy's dates, inclusive of the
  // first and last day. (YYYY-MM-DD strings compare correctly as plain text.)
  if (claim.incidentDate < policy.startDate || claim.incidentDate > policy.endDate) {
    return { decision: "rejected", reason: "incident_outside_policy_period" };
  }

  // Rule 3: no duplicates.
  if (isDuplicate) return { decision: "rejected", reason: "duplicate_claim" };

  // Rule 4: the policy number the customer typed must appear in the document.
  // If it doesn't, a person should check: maybe a typo, maybe the wrong file.
  // The lines are joined with no separator so a number that was split across two
  // lines still matches.
  const documentText = normalize(documentLines.join(""));
  if (!documentText.includes(normalize(claim.policyNumber))) {
    return { decision: "manual_review", reason: "policy_number_not_in_document" };
  }

  // Rule 5: large claims always get human eyes. An amount exactly AT the limit
  // is still auto-approved; only amounts above it go to review.
  if (claim.amount > autoApproveLimit) {
    return { decision: "manual_review", reason: "amount_over_threshold" };
  }

  // Everything checks out.
  return { decision: "approved", reason: "all_checks_passed" };
}
