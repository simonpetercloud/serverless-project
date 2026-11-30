// Workflow step: load the data, then let rules.ts decide.
// Called by the state machine (not by API Gateway).

import { GetCommand, QueryCommand } from "@aws-sdk/lib-dynamodb";
import { docClient } from "../../shared/dynamo";
import { requireEnv } from "../../shared/env";
import type { Claim, Policy } from "../../shared/types";
import { type Decision, evaluateClaim } from "./rules";

// What the workflow passes in: the claim ID plus the text Textract read.
interface ValidateEvent {
  claimId: string;
  lines: string[];
}

// Has this customer already submitted the same claim? "Same" means: same
// policy, same incident date and same amount, and not already rejected.
async function findDuplicate(claim: Claim): Promise<boolean> {
  let lastKey: Record<string, unknown> | undefined;

  // DynamoDB returns results in pages. Keep asking for the next page until we
  // find a duplicate or run out of pages.
  do {
    const page = await docClient.send(
      new QueryCommand({
        TableName: requireEnv("CLAIMS_TABLE"),
        // Use the customer-index (see infra/07_dynamodb.tf) to list one customer's claims.
        IndexName: requireEnv("CUSTOMER_INDEX"),
        KeyConditionExpression: "customerId = :customer",
        // The filter then keeps only claims that match on the details.
        // "claimId <> :id" excludes the claim we are checking, so it can't match itself.
        // "#s" stands in for "status", which is a reserved word in DynamoDB.
        FilterExpression:
          "policyNumber = :policy AND incidentDate = :date AND amount = :amount AND claimId <> :id AND #s <> :rejected",
        ExpressionAttributeNames: { "#s": "status" },
        ExpressionAttributeValues: {
          ":customer": claim.customerId,
          ":policy": claim.policyNumber,
          ":date": claim.incidentDate,
          ":amount": claim.amount,
          ":id": claim.claimId,
          ":rejected": "rejected",
        },
        ExclusiveStartKey: lastKey, // where the previous page stopped
      }),
    );
    if ((page.Items?.length ?? 0) > 0) return true;
    lastKey = page.LastEvaluatedKey; // undefined when there are no more pages
  } while (lastKey);

  return false;
}

export const handler = async (event: ValidateEvent): Promise<Decision> => {
  // 1. Load the claim. It must exist, because the workflow only starts after
  //    the claim record was created. Throwing here makes the workflow mark it failed.
  const claimResult = await docClient.send(
    new GetCommand({ TableName: requireEnv("CLAIMS_TABLE"), Key: { claimId: event.claimId } }),
  );
  const claim = claimResult.Item as Claim | undefined;
  if (!claim) throw new Error("ClaimNotFound");

  // 2. Load the policy the customer named. It may not exist; rules.ts handles that.
  const policyResult = await docClient.send(
    new GetCommand({
      TableName: requireEnv("POLICIES_TABLE"),
      Key: { policyNumber: claim.policyNumber },
    }),
  );
  const policy = policyResult.Item as Policy | undefined;

  // 3. Hand everything to the rules.
  return evaluateClaim({
    claim,
    policy,
    isDuplicate: await findDuplicate(claim),
    documentLines: event.lines,
    autoApproveLimit: Number(requireEnv("AUTO_APPROVE_LIMIT")),
  });
};
