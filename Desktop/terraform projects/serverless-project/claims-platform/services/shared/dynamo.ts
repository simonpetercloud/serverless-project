import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, GetCommand, PutCommand } from "@aws-sdk/lib-dynamodb";
import type { ClaimRecord } from "./types.js";

// Construct the client once so Lambda can reuse its connection pool between invocations.
const client = DynamoDBDocumentClient.from(
  new DynamoDBClient({ region: process.env.AWS_REGION ?? "us-east-1" }),
  { marshallOptions: { removeUndefinedValues: true } },
);

// Fail clearly from each operation if Terraform did not provide the table name.
const tableName = process.env.DYNAMO_TABLE_NAME ?? "";

/** Writes a claim once; the condition prevents accidental replacement of an existing ID. */
export async function putClaim(claim: ClaimRecord): Promise<void> {
  if (!tableName) {
    throw new Error("DYNAMO_TABLE_NAME is not configured");
  }

  await client.send(
    new PutCommand({
      TableName: tableName,
      Item: claim,
      ConditionExpression: "attribute_not_exists(claimId)",
    }),
  );
}

/** Reads one claim consistently by its partition key. */
export async function getClaim(claimId: string): Promise<ClaimRecord | undefined> {
  if (!tableName) {
    throw new Error("DYNAMO_TABLE_NAME is not configured");
  }

  const result = await client.send(
    new GetCommand({
      TableName: tableName,
      Key: { claimId },
      ConsistentRead: true,
    }),
  );

  return result.Item as ClaimRecord | undefined;
}
