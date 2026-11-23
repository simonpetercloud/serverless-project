import { randomUUID } from "node:crypto";
import { PutObjectCommand, S3Client } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import type { APIGatewayProxyEvent, APIGatewayProxyHandler } from "aws-lambda";
import { putClaim } from "../../shared/dynamo.js";
import { jsonResponse } from "../../shared/response.js";
import { getUserContext, type ClaimRecord, type CreateClaimRequest } from "../../shared/types.js";

// Reuse the SDK client across warm Lambda invocations.
const s3 = new S3Client({ region: process.env.AWS_REGION ?? "us-east-1" });

// Only these upload content types are accepted by the Phase 1 API.
const allowedContentTypes: Record<string, string> = {
  "application/pdf": "pdf",
  "image/jpeg": "jpg",
  "image/png": "png",
};

/** Authenticates a customer, stores a submitted claim, and returns its signed S3 upload request. */
export const handler: APIGatewayProxyHandler = async (event) => {
  // The API Gateway authorizer verifies the token; this function enforces application group access.
  const user = getUserContext(event);
  if (!user) {
    return jsonResponse(401, { message: "A valid user token is required." });
  }

  const customerGroup = process.env.CUSTOMER_GROUP_NAME ?? "customer";
  if (!user.groups.includes(customerGroup)) {
    return jsonResponse(403, { message: "Only customers can create claims." });
  }

  // Validate the request before creating identifiers or calling AWS services.
  const request = parseRequest(event);
  if (!request) {
    return jsonResponse(400, {
      message: "Request body must include a supported contentType: application/pdf, image/jpeg, or image/png.",
    });
  }

  const bucket = process.env.UPLOAD_BUCKET_NAME;
  const kmsKeyArn = process.env.UPLOAD_KMS_KEY_ARN;
  if (!bucket || !kmsKeyArn) {
    console.error("upload storage configuration is missing");
    return jsonResponse(500, { message: "Claim upload is not configured." });
  }

  // Use a server-generated ID and a fixed object name so client filenames cannot shape S3 keys.
  const claimId = randomUUID();
  const s3Key = `uploads/${claimId}/document.${allowedContentTypes[request.contentType]}`;
  const expiresIn = Number(process.env.UPLOAD_URL_TTL_SECONDS ?? "900");
  const createdAt = new Date().toISOString();

  try {
    // Sign the exact content type and KMS headers that the browser must include in its PUT.
    const command = new PutObjectCommand({
      Bucket: bucket,
      Key: s3Key,
      ContentType: request.contentType,
      ServerSideEncryption: "aws:kms",
      SSEKMSKeyId: kmsKeyArn,
    });
    const uploadUrl = await getSignedUrl(s3, command, { expiresIn });

    // Persist metadata before returning the URL so every issued upload has a claim record.
    const claim: ClaimRecord = {
      claimId,
      customerId: user.subject,
      status: "submitted",
      createdAt,
      s3Key,
      contentType: request.contentType,
    };
    await putClaim(claim);

    return jsonResponse(201, {
      claimId,
      uploadUrl,
      uploadHeaders: {
        "Content-Type": request.contentType,
        "x-amz-server-side-encryption": "aws:kms",
        "x-amz-server-side-encryption-aws-kms-key-id": kmsKeyArn,
      },
      expiresInSeconds: expiresIn,
    });
  } catch (error) {
    // Log only the error type; do not put tokens, document contents, or personal data in logs.
    const errorName = error instanceof Error ? error.name : "UnknownError";
    console.error("claim creation failed", { errorName });
    return jsonResponse(500, { message: "The claim could not be created." });
  }
};

/** Parses API Gateway JSON (including base64 bodies) and accepts only supported content types. */
function parseRequest(event: APIGatewayProxyEvent): CreateClaimRequest | undefined {
  if (!event.body) {
    return undefined;
  }

  try {
    const raw = event.isBase64Encoded
      ? Buffer.from(event.body, "base64").toString("utf8")
      : event.body;
    const value: unknown = JSON.parse(raw);
    if (typeof value !== "object" || value === null || Array.isArray(value)) {
      return undefined;
    }

    const contentType = (value as Record<string, unknown>).contentType;
    if (typeof contentType !== "string" || !Object.hasOwn(allowedContentTypes, contentType)) {
      return undefined;
    }

    return { contentType };
  } catch {
    return undefined;
  }
}
