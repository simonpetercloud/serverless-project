import type { APIGatewayProxyEvent } from "aws-lambda";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { putClaim } from "../../shared/dynamo.js";
import { handler } from "../src/handler.js";

// Replace AWS data access and URL signing so these cases stay local and deterministic.
vi.mock("../../shared/dynamo.js", () => ({
  putClaim: vi.fn(),
  getClaim: vi.fn(),
}));

vi.mock("@aws-sdk/s3-request-presigner", () => ({
  getSignedUrl: vi.fn(),
}));

const putClaimMock = vi.mocked(putClaim);
const getSignedUrlMock = vi.mocked(getSignedUrl);

describe("create claim handler", () => {
  // Set the same required configuration that Lambda receives from Terraform.
  beforeEach(() => {
    vi.clearAllMocks();
    process.env.ALLOWED_ORIGIN = "http://localhost:5173";
    process.env.CUSTOMER_GROUP_NAME = "customer";
    process.env.UPLOAD_BUCKET_NAME = "claims-test-uploads";
    process.env.UPLOAD_KMS_KEY_ARN = "arn:aws:kms:us-east-2:123456789012:key/test-key";
    process.env.UPLOAD_URL_TTL_SECONDS = "900";
    getSignedUrlMock.mockResolvedValue("https://example.test/presigned-upload");
    putClaimMock.mockResolvedValue(undefined);
  });

  it("creates a submitted claim for a customer and returns a signed upload URL", async () => {
    const response = await handler(apiEvent({ contentType: "application/pdf" }));

    expect(response.statusCode).toBe(201);
    const result = JSON.parse(response.body) as {
      claimId: string;
      uploadUrl: string;
      uploadHeaders: Record<string, string>;
      expiresInSeconds: number;
    };
    expect(result.claimId).toMatch(/^[0-9a-f-]{36}$/i);
    expect(result.uploadUrl).toBe("https://example.test/presigned-upload");
    expect(result.expiresInSeconds).toBe(900);
    expect(result.uploadHeaders).toMatchObject({
      "Content-Type": "application/pdf",
      "x-amz-server-side-encryption": "aws:kms",
      "x-amz-server-side-encryption-aws-kms-key-id": process.env.UPLOAD_KMS_KEY_ARN,
    });
    expect(putClaimMock).toHaveBeenCalledWith(
      expect.objectContaining({
        claimId: result.claimId,
        customerId: "customer-123",
        status: "submitted",
        contentType: "application/pdf",
        s3Key: `uploads/${result.claimId}/document.pdf`,
      }),
    );
    expect(getSignedUrlMock).toHaveBeenCalledTimes(1);
  });

  it("rejects a user who is not in the customer group", async () => {
    const response = await handler(apiEvent({ contentType: "application/pdf" }, "adjuster"));

    expect(response.statusCode).toBe(403);
    expect(putClaimMock).not.toHaveBeenCalled();
    expect(getSignedUrlMock).not.toHaveBeenCalled();
  });

  it("rejects an unsupported file content type", async () => {
    const response = await handler(apiEvent({ contentType: "text/plain" }));

    expect(response.statusCode).toBe(400);
    expect(putClaimMock).not.toHaveBeenCalled();
    expect(getSignedUrlMock).not.toHaveBeenCalled();
  });

  it("rejects a malformed request body", async () => {
    const response = await handler(apiEvent("not-json"));

    expect(response.statusCode).toBe(400);
  });
});

/** Builds the small API Gateway event shape used by the create-handler cases. */
function apiEvent(body: unknown, group = "customer"): APIGatewayProxyEvent {
  return {
    body: typeof body === "string" ? body : JSON.stringify(body),
    isBase64Encoded: false,
    pathParameters: null,
    requestContext: {
      authorizer: {
        claims: {
          sub: "customer-123",
          "cognito:groups": JSON.stringify([group]),
        },
      },
    },
  } as unknown as APIGatewayProxyEvent;
}
