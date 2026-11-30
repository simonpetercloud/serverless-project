// GET /claims/{id}
//
// Returns a claim's status. A customer may only see THEIR OWN claims;
// adjusters may see any claim.

import { GetCommand } from "@aws-sdk/lib-dynamodb";
import type { APIGatewayProxyEvent, APIGatewayProxyResult } from "aws-lambda";
import { getCaller, isAdjuster } from "../../shared/auth";
import { docClient } from "../../shared/dynamo";
import { requireEnv } from "../../shared/env";
import { json } from "../../shared/response";
import type { Claim } from "../../shared/types";

export const handler = async (event: APIGatewayProxyEvent): Promise<APIGatewayProxyResult> => {
  // Who is asking?
  const caller = getCaller(event);
  if (!caller) return json(401, { message: "Unauthorized" });

  // The {id} from the URL (see infra/13_apigw.tf).
  const claimId = event.pathParameters?.id;
  if (!claimId) return json(400, { message: "Missing claim id" });

  // Fetch the record by its primary key.
  const result = await docClient.send(
    new GetCommand({ TableName: requireEnv("TABLE_NAME"), Key: { claimId } }),
  );
  const claim = result.Item as Claim | undefined;

  // ACCESS CONTROL. Return 404 both when the claim doesn't exist AND when it
  // belongs to someone else. Returning 403 ("forbidden") for other people's
  // claims would confirm that the ID exists, letting an attacker probe IDs.
  if (!claim || (claim.customerId !== caller.sub && !isAdjuster(caller))) {
    return json(404, { message: "Claim not found" });
  }

  // Return only what the customer needs. customerId, s3Key and the amount stay private.
  return json(200, {
    claimId: claim.claimId,
    status: claim.status,
    createdAt: claim.createdAt,
    reason: claim.reason, // undefined until the workflow sets it (JSON.stringify omits it)
  });
};
