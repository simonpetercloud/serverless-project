import type { APIGatewayProxyEvent } from "aws-lambda";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { getClaim } from "../../shared/dynamo.js";
import { handler } from "../src/handler.js";
import type { ClaimRecord } from "../../shared/types.js";

// Stub DynamoDB so authorization behavior can be tested without AWS credentials.
vi.mock("../../shared/dynamo.js", () => ({
  putClaim: vi.fn(),
  getClaim: vi.fn(),
}));

const getClaimMock = vi.mocked(getClaim);

// Reused record fixture; individual tests vary the caller rather than the stored item.
const storedClaim: ClaimRecord = {
  claimId: "claim-123",
  customerId: "customer-123",
  status: "submitted",
  createdAt: "2026-01-02T03:04:05.000Z",
  s3Key: "uploads/claim-123/document.pdf",
  contentType: "application/pdf",
};

describe("get claim handler", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    process.env.ALLOWED_ORIGIN = "http://localhost:5173";
    process.env.ADJUSTER_GROUP_NAME = "adjuster";
  });

  it("returns the status to the claim owner", async () => {
    getClaimMock.mockResolvedValue(storedClaim);

    const response = await handler(apiEvent("customer-123", ["customer"]));

    expect(response.statusCode).toBe(200);
    expect(JSON.parse(response.body)).toEqual({
      claimId: "claim-123",
      status: "submitted",
      createdAt: storedClaim.createdAt,
    });
    expect(getClaimMock).toHaveBeenCalledWith("claim-123");
  });

  it("returns 404 when a customer requests another customer's claim", async () => {
    getClaimMock.mockResolvedValue(storedClaim);

    const response = await handler(apiEvent("different-customer", ["customer"]));

    expect(response.statusCode).toBe(404);
    expect(JSON.parse(response.body)).toEqual({ message: "Claim not found." });
  });

  it("allows an adjuster to read any claim", async () => {
    getClaimMock.mockResolvedValue(storedClaim);

    const response = await handler(apiEvent("adjuster-456", ["adjuster"]));

    expect(response.statusCode).toBe(200);
  });

  it("returns 404 for a claim ID that is not stored", async () => {
    getClaimMock.mockResolvedValue(undefined);

    const response = await handler(apiEvent("customer-123", ["customer"]));

    expect(response.statusCode).toBe(404);
  });

  it("requires an authenticated subject", async () => {
    const response = await handler(apiEventWithoutUser());

    expect(response.statusCode).toBe(401);
    expect(getClaimMock).not.toHaveBeenCalled();
  });
});

/** Builds an authenticated GET event with the requested caller identity and groups. */
function apiEvent(subject: string, groups: string[]): APIGatewayProxyEvent {
  return {
    body: null,
    isBase64Encoded: false,
    pathParameters: { claimId: "claim-123" },
    requestContext: {
      authorizer: {
        claims: {
          sub: subject,
          "cognito:groups": JSON.stringify(groups),
        },
      },
    },
  } as unknown as APIGatewayProxyEvent;
}

/** Builds a request with no authorizer claims to exercise the unauthenticated path. */
function apiEventWithoutUser(): APIGatewayProxyEvent {
  return {
    body: null,
    isBase64Encoded: false,
    pathParameters: { claimId: "claim-123" },
    requestContext: { authorizer: null },
  } as unknown as APIGatewayProxyEvent;
}
