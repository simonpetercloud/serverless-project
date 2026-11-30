// POST /claims
//
// What this Lambda does, step by step:
//   1. Find out who is calling (from the verified Cognito token)
//   2. Validate the JSON the customer sent
//   3. Save a new claim record with status "submitted"
//   4. Return the claim ID plus a presigned URL so the customer can upload the
//      document directly to S3 (the file never passes through this code)

import { randomUUID } from "node:crypto";
import { PutObjectCommand } from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { PutCommand } from "@aws-sdk/lib-dynamodb";
import type { APIGatewayProxyEvent, APIGatewayProxyResult } from "aws-lambda";
import { getCaller } from "../../shared/auth";
import { docClient } from "../../shared/dynamo";
import { requireEnv } from "../../shared/env";
import { json } from "../../shared/response";
import { s3Client } from "../../shared/s3";
import type { Claim } from "../../shared/types";
import { parseClaimInput } from "./input";

// Makes a file name safe to use as part of an S3 key: only letters, digits,
// dots, underscores and hyphens survive, and it is capped at 100 characters.
// This also stops tricks like "../../other-claim/file.pdf".
function sanitizeFileName(name: string): string {
  return name.replace(/[^A-Za-z0-9._-]/g, "_").slice(0, 100) || "document";
}

// "handler" is the function Lambda calls for each request
// (infra/10-lambda.tf: handler = "index.handler").
export const handler = async (event: APIGatewayProxyEvent): Promise<APIGatewayProxyResult> => {
  // 1. Who is calling? API Gateway already verified the token, so no identity
  //    here would mean something is misconfigured: refuse the request.
  const caller = getCaller(event);
  if (!caller) return json(401, { message: "Unauthorized" });

  // 2. Read and validate the body. JSON.parse throws on bad JSON, hence try/catch.
  let body: Record<string, unknown> = {};
  try {
    body = event.body ? JSON.parse(event.body) : {};
  } catch {
    return json(400, { message: "Body must be valid JSON" });
  }
  if (typeof body !== "object" || body === null || Array.isArray(body)) {
    return json(400, { message: "Body must be a JSON object" });
  }

  const parsed = parseClaimInput(body, new Date(), process.env.TEXT_EXTRACTION_MODE ?? "pdf");
  if (!parsed.ok) return json(400, { message: parsed.message });
  const input = parsed.value;

  // 3. Create the claim. The ID is random, so it can't be guessed.
  //    The S3 key puts each claim's file in its own "folder": uploads/<claimId>/<file>
  const claimId = randomUUID();
  const s3Key = `uploads/${claimId}/${sanitizeFileName(input.fileName)}`;

  const claim: Claim = {
    claimId,
    customerId: caller.sub, // ownership comes from the token, NEVER from the request body
    status: "submitted",
    createdAt: new Date().toISOString(),
    s3Key,
    contentType: input.contentType,
    policyNumber: input.policyNumber,
    incidentDate: input.incidentDate,
    amount: input.amount,
  };

  await docClient.send(
    new PutCommand({
      TableName: requireEnv("TABLE_NAME"),
      Item: claim,
      // Safety check: fail instead of overwriting if this ID somehow already exists.
      ConditionExpression: "attribute_not_exists(claimId)",
    }),
  );

  // 4. Make the presigned upload URL. It is a normal S3 URL with a signature in
  //    it: whoever holds it can PUT ONE file to exactly this key, until it
  //    expires. The ContentType is part of the signature, so the upload must use
  //    the same Content-Type header or S3 rejects it.
  const expiresIn = Number(process.env.URL_EXPIRY_SECONDS ?? 300);
  const uploadUrl = await getSignedUrl(
    s3Client,
    new PutObjectCommand({ Bucket: requireEnv("BUCKET_NAME"), Key: s3Key, ContentType: input.contentType }),
    { expiresIn },
  );

  // 201 = "Created".
  return json(201, { claimId, uploadUrl, expiresInSeconds: expiresIn });
};
