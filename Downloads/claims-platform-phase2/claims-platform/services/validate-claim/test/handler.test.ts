// Tests for the data-loading side of validate-claim. DynamoDB is mocked.
import { GetCommand, QueryCommand } from "@aws-sdk/lib-dynamodb";
import { mockClient } from "aws-sdk-client-mock";
import { beforeEach, describe, expect, it } from "vitest";
import { docClient } from "../../shared/dynamo";
import { handler } from "../src/handler";

const ddbMock = mockClient(docClient);

// A claim and policy that pass every rule.
const claim = {
  claimId: "c1",
  customerId: "cust-1",
  status: "processing",
  policyNumber: "POL-1001",
  incidentDate: "2026-06-15",
  amount: 250000,
};
const policy = { policyNumber: "POL-1001", startDate: "2026-01-01", endDate: "2026-12-31" };
const lines = ["Policy Number: POL-1001"];

beforeEach(() => {
  ddbMock.reset();
  process.env.CLAIMS_TABLE = "claims-test";
  process.env.POLICIES_TABLE = "policies-test";
  process.env.CUSTOMER_INDEX = "customer-index";
  process.env.AUTO_APPROVE_LIMIT = "1000000";

  // Default fake database: the claim and policy exist, and there are no duplicates.
  // The second argument makes each fake answer only for that table.
  ddbMock.on(GetCommand, { TableName: "claims-test" }).resolves({ Item: claim });
  ddbMock.on(GetCommand, { TableName: "policies-test" }).resolves({ Item: policy });
  ddbMock.on(QueryCommand).resolves({ Items: [] });
});

describe("validate-claim handler", () => {
  it("approves a valid claim", async () => {
    expect(await handler({ claimId: "c1", lines })).toEqual({
      decision: "approved",
      reason: "all_checks_passed",
    });
  });

  it("rejects when the policy is not found", async () => {
    ddbMock.on(GetCommand, { TableName: "policies-test" }).resolves({}); // no Item
    const result = await handler({ claimId: "c1", lines });
    expect(result.reason).toBe("policy_not_found");
  });

  it("rejects a duplicate found through the customer index", async () => {
    ddbMock.on(QueryCommand).resolves({ Items: [{ claimId: "c0" }] });
    const result = await handler({ claimId: "c1", lines });
    expect(result.reason).toBe("duplicate_claim");
  });

  it("keeps paging the index until it finds a duplicate", async () => {
    ddbMock
      .on(QueryCommand)
      .resolvesOnce({ Items: [], LastEvaluatedKey: { claimId: "x" } }) // page 1: nothing, more pages exist
      .resolvesOnce({ Items: [{ claimId: "c0" }] }); // page 2: a duplicate
    const result = await handler({ claimId: "c1", lines });
    expect(result.reason).toBe("duplicate_claim");
  });

  it("throws when the claim does not exist", async () => {
    ddbMock.on(GetCommand, { TableName: "claims-test" }).resolves({});
    await expect(handler({ claimId: "nope", lines })).rejects.toThrow("ClaimNotFound");
  });
});
