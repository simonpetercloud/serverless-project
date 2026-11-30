import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient } from "@aws-sdk/lib-dynamodb";

// One DynamoDB client, created ONCE when the Lambda starts and reused for every
// request that Lambda instance handles. (Creating a client per request is slow.)
//
// The "document client" wraps the basic client so we can use plain JavaScript
// values like { status: "approved" } instead of DynamoDB's raw format
// { status: { S: "approved" } }.
export const docClient = DynamoDBDocumentClient.from(new DynamoDBClient({}));
