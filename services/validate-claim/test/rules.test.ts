// Tests for the business rules. No mocks needed: rules.ts is pure logic.
import { describe, expect, it } from "vitest";
import type { Claim, Policy } from "../../shared/types";
import { evaluateClaim } from "../src/rules";

// A claim and policy that pass every rule. Each test changes ONE thing.
const claim: Claim = {
  claimId: "c1",
  customerId: "cust-1",
  status: "processing",
  createdAt: "2026-11-27T10:00:00.000Z",
  s3Key: "uploads/c1/doc.pdf",
  contentType: "application/pdf",
  policyNumber: "POL-1001",
  incidentDate: "2026-06-15",
  amount: 250000,
};

const policy: Policy = { policyNumber: "POL-1001", startDate: "2026-01-01", endDate: "2026-12-31" };
const goodDoc = ["REPAIR ESTIMATE", "Policy Number: POL-1001", "Total: NGN 250,000"];

// The "everything is fine" input; tests override single fields with { ...base, x: y }.
const base = { claim, policy, isDuplicate: false, documentLines: goodDoc, autoApproveLimit: 1_000_000 };

describe("evaluateClaim", () => {
  it("approves a valid claim", () => {
    expect(evaluateClaim(base)).toEqual({ decision: "approved", reason: "all_checks_passed" });
  });

  it("rejects when the policy does not exist", () => {
    expect(evaluateClaim({ ...base, policy: undefined })).toEqual({
      decision: "rejected",
      reason: "policy_not_found",
    });
  });

  it("rejects an incident before the policy starts", () => {
    const r = evaluateClaim({ ...base, claim: { ...claim, incidentDate: "2025-12-31" } });
    expect(r).toEqual({ decision: "rejected", reason: "incident_outside_policy_period" });
  });

  it("rejects an incident after the policy ends", () => {
    const r = evaluateClaim({ ...base, claim: { ...claim, incidentDate: "2027-01-01" } });
    expect(r.reason).toBe("incident_outside_policy_period");
  });

  // Boundary test: the first and last day of the policy are still covered.
  it("accepts incidents on the first and last day of the policy", () => {
    expect(evaluateClaim({ ...base, claim: { ...claim, incidentDate: "2026-01-01" } }).decision).toBe("approved");
    expect(evaluateClaim({ ...base, claim: { ...claim, incidentDate: "2026-12-31" } }).decision).toBe("approved");
  });

  it("rejects a duplicate", () => {
    expect(evaluateClaim({ ...base, isDuplicate: true })).toEqual({
      decision: "rejected",
      reason: "duplicate_claim",
    });
  });

  it("sends the claim to manual review when the policy number is not in the document", () => {
    const r = evaluateClaim({ ...base, documentLines: ["REPAIR ESTIMATE", "Total: NGN 250,000"] });
    expect(r).toEqual({ decision: "manual_review", reason: "policy_number_not_in_document" });
  });

  it("finds the policy number despite spacing, case and punctuation differences", () => {
    const r = evaluateClaim({ ...base, documentLines: ["policy no.", "pol 1001"] });
    expect(r.decision).toBe("approved");
  });

  it("sends an amount over the limit to manual review", () => {
    const r = evaluateClaim({ ...base, claim: { ...claim, amount: 1_000_001 } });
    expect(r).toEqual({ decision: "manual_review", reason: "amount_over_threshold" });
  });

  // Boundary test: exactly AT the limit is still fine.
  it("approves an amount exactly at the limit", () => {
    expect(evaluateClaim({ ...base, claim: { ...claim, amount: 1_000_000 } }).decision).toBe("approved");
  });

  // Order test: a hard rejection must win over review rules.
  it("checks hard rejections before review rules", () => {
    const r = evaluateClaim({
      ...base,
      claim: { ...claim, amount: 9_999_999 }, // would be manual review...
      documentLines: [], // ...and the document is empty (also manual review)...
      isDuplicate: true, // ...but a duplicate is a hard rejection, so it wins
    });
    expect(r.reason).toBe("duplicate_claim");
  });
});
