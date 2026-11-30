// Shared TypeScript types, used by more than one Lambda.
// Types exist only while you write and compile code. They are erased at runtime,
// but they let the editor catch mistakes such as a misspelled field name.

// Every state a claim can be in. A claim moves through these as the workflow runs:
//   submitted -> processing -> approved | manual_review | rejected   (or "failed" on error)
export type ClaimStatus =
  | "submitted" // created by POST /claims, waiting for the file to be uploaded
  | "processing" // the workflow has picked it up
  | "approved" // all checks passed
  | "manual_review" // a person needs to look at it
  | "rejected" // failed a hard rule
  | "failed"; // something broke unexpectedly

// One record in the claims DynamoDB table.
export interface Claim {
  claimId: string; // random UUID, the table's primary key
  customerId: string; // the Cognito "sub" of the customer who owns the claim
  status: ClaimStatus;
  createdAt: string; // ISO timestamp, e.g. 2026-11-27T17:31:06.296Z
  s3Key: string; // where the uploaded document lives in the bucket
  contentType: string; // e.g. application/pdf
  policyNumber: string; // what the customer says their policy number is
  incidentDate: string; // YYYY-MM-DD
  amount: number; // claimed amount, in naira (NGN)
  reason?: string; // set by the workflow, e.g. "duplicate_claim"
  decidedAt?: string; // when the workflow made its decision
  // The "?" means the field is optional: it doesn't exist until the workflow sets it.
}

// One record in the policies DynamoDB table.
export interface Policy {
  policyNumber: string;
  startDate: string; // YYYY-MM-DD, first day the policy covers
  endDate: string; // YYYY-MM-DD, last day the policy covers
}
