// Unit tests for POST /claims. They run on your laptop, in memory: no AWS
// account and no network are used. AWS calls are replaced by "mocks" (fakes).

import { mockClient } from "aws-sdk-client-mock";
import { PutCommand } from "@aws-sdk/lib-dynamodb";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { docClient } from "../../shared/dynamo";
import { makeEvent } from "../../shared/testing";

// Replace the URL signer with a fake that returns a fixed string. (Signing
// needs AWS credentials, and these tests don't care about the real signature.)
vi.mock("@aws-sdk/s3-request-presigner", () => ({
  getSignedUrl: vi.fn().mockResolvedValue("https://example-bucket.s3.amazonaws.com/signed"),
}));

// Imported AFTER vi.mock above, so the handler picks up the fake signer.
import { handler } from "../src/handler";

// Replace the DynamoDB client's send() with a fake that records its calls.
const ddbMock = mockClient(docClient);

// A request body that passes every validation rule. Each test copies it and
// breaks ONE field, so a failure tells you exactly which rule is at fault.
const validBody = {
  fileName: "report.pdf",
  contentType: "application/pdf",
  policyNumber: "pol-1001", // lower case on purpose: the handler should normalise it
  incidentDate: "2026-06-15",
  amount: 250000,
};

// Runs before every test so tests can't affect each other.
beforeEach(() => {
  ddbMock.reset();
  ddbMock.on(PutCommand).resolves({}); // pretend every save succeeds
  process.env.TABLE_NAME = "claims-test";
  process.env.BUCKET_NAME = "uploads-test";
  process.env.URL_EXPIRY_SECONDS = "300";
});

describe("create-claim", () => {
  it("creates a submitted claim owned by the caller and returns an upload URL", async () => {
    const res = await handler(makeEvent({ sub: "cust-1", body: validBody }));

    expect(res.statusCode).toBe(201);
    const body = JSON.parse(res.body);
    expect(body.claimId).toMatch(/^[0-9a-f-]{36}$/); // looks like a UUID
    expect(body.uploadUrl).toContain("https://");

    // Inspect what the handler tried to save to DynamoDB.
    const item = ddbMock.commandCalls(PutCommand)[0].args[0].input.Item!;
    expect(item.customerId).toBe("cust-1");
    expect(item.status).toBe("submitted");
    expect(item.policyNumber).toBe("POL-1001"); // normalised to upper case
    expect(item.incidentDate).toBe("2026-06-15");
    expect(item.amount).toBe(250000);
  });

  // it.each runs the same test once per row: [name, a body with one thing wrong].
  it.each([
    ["unsupported content type", { ...validBody, contentType: "application/x-msdownload" }],
    ["missing policy number", { ...validBody, policyNumber: undefined }],
    ["malformed policy number", { ...validBody, policyNumber: "bad number!" }],
    ["missing incident date", { ...validBody, incidentDate: undefined }],
    ["impossible incident date", { ...validBody, incidentDate: "2026-02-31" }],
    ["future incident date", { ...validBody, incidentDate: "2999-01-01" }],
    ["missing amount", { ...validBody, amount: undefined }],
    ["amount as string", { ...validBody, amount: "250000" }],
    ["negative amount", { ...validBody, amount: -5 }],
  ])("rejects %s", async (_name, body) => {
    const res = await handler(makeEvent({ body }));
    expect(res.statusCode).toBe(400);
    // A bad request must never create a record.
    expect(ddbMock.commandCalls(PutCommand)).toHaveLength(0);
  });

  it("rejects invalid JSON", async () => {
    const event = makeEvent();
    event.body = "{not json"; // deliberately broken
    const res = await handler(event);
    expect(res.statusCode).toBe(400);
  });

  it("returns 401 when there is no authenticated user", async () => {
    const res = await handler(makeEvent({ sub: null, body: validBody }));
    expect(res.statusCode).toBe(401);
  });
});
