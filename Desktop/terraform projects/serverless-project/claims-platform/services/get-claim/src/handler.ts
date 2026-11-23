import type { APIGatewayProxyHandler } from "aws-lambda";
import { getClaim } from "../../shared/dynamo.js";
import { jsonResponse } from "../../shared/response.js";
import { getUserContext } from "../../shared/types.js";

/** Returns a claim's public status to its owner or to a member of the adjuster group. */
export const handler: APIGatewayProxyHandler = async (event) => {
  // Require a subject from the Cognito authorizer before looking up a claim.
  const user = getUserContext(event);
  if (!user) {
    return jsonResponse(401, { message: "A valid user token is required." });
  }

  const claimId = event.pathParameters?.claimId;
  if (!claimId) {
    return jsonResponse(400, { message: "claimId is required." });
  }

  try {
    // Read the item by its primary key, then apply the ownership rule in application code.
    const claim = await getClaim(claimId);
    if (!claim) {
      return jsonResponse(404, { message: "Claim not found." });
    }

    // Adjusters may read any item; other users must own the requested claim.
    const adjusterGroup = process.env.ADJUSTER_GROUP_NAME ?? "adjuster";
    const isAdjuster = user.groups.includes(adjusterGroup);
    if (!isAdjuster && claim.customerId !== user.subject) {
      // Return the same response for a missing and another customer's claim.
      return jsonResponse(404, { message: "Claim not found." });
    }

    return jsonResponse(200, {
      claimId: claim.claimId,
      status: claim.status,
      createdAt: claim.createdAt,
    });
  } catch (error) {
    // Keep logs free of claim contents and identifiers while retaining a useful error category.
    const errorName = error instanceof Error ? error.name : "UnknownError";
    console.error("claim lookup failed", { errorName });
    return jsonResponse(500, { message: "The claim could not be retrieved." });
  }
};
