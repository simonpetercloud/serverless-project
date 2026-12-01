// Unit tests for GET /claims/{id}, focused on ACCESS CONTROL.
import { mockClient } from "aws-sdk-client-mock";
import { GetCommand } from "@aws-sdk/lib-dynamodb";
import { beforeEach, describe, expect, it } from "vitest";
import { docClient } from "../../shared/dynamo";
import { makeEvent } from "../../shared/testing";
import { handler } from "../src/handler";

const ddbMock = mockClient(docClient);

// A claim owned by "cust-1", as it would be stored in DynamoDB.
const claim = {
  claimId: "claim-1",
  customerId: "cust-1",
  status: "submitted",
  createdAt: "2026-11-24T10:00:00.000Z",
  s3Key: "uploads/claim-1/report.pdf",
  contentType: "application/pdf",
};

beforeEach(() => {
  ddbMock.reset();
  process.env.TABLE_NAME = "claims-test";
});

describe("get-claim", () => {
  it("returns the claim to its owner", async () => {
    ddbMock.on(GetCommand).resolves({ Item: claim });
    const res = await handler(makeEvent({ sub: "cust-1", id: "claim-1", groups: "customer" }));

    expect(res.statusCode).toBe(200);
    const body = JSON.parse(res.body);
    expect(body.status).toBe("submitted");
    expect(body.customerId).toBeUndefined(); // private fields are not leaked
  });

  it("returns 404 (not 403) when another customer asks for it", async () => {
    ddbMock.on(GetCommand).resolves({ Item: claim });
    // "cust-2" is not the owner and is not an adjuster.
    const res = await handler(makeEvent({ sub: "cust-2", id: "claim-1", groups: "customer" }));
    expect(res.statusCode).toBe(404);
  });

  it("lets an adjuster read any claim", async () => {
    ddbMock.on(GetCommand).resolves({ Item: claim });
    // The bracketed format is how Cognito sends a user who is in several groups.
    const res = await handler(makeEvent({ sub: "adj-1", id: "claim-1", groups: "[customer adjuster]" }));
    expect(res.statusCode).toBe(200);
  });

  it("returns 404 when the claim does not exist", async () => {
    ddbMock.on(GetCommand).resolves({}); // DynamoDB returns no Item
    const res = await handler(makeEvent({ id: "nope" }));
    expect(res.statusCode).toBe(404);
  });

  it("returns 401 with no authenticated user", async () => {
    const res = await handler(makeEvent({ sub: null, id: "claim-1" }));
    expect(res.statusCode).toBe(401);
  });
});
