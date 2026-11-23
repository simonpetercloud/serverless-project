import type { APIGatewayProxyEvent } from "aws-lambda";

/** Claim lifecycle values; Phase 1 writes submitted while later phases add processing outcomes. */
export type ClaimStatus = "submitted" | "processing" | "approved" | "manual_review" | "rejected";

/** DynamoDB representation for one claim and its uploaded document metadata. */
export interface ClaimRecord {
  claimId: string;
  customerId: string;
  status: ClaimStatus;
  createdAt: string;
  s3Key: string;
  contentType: string;
}

/** Fields accepted from a POST /claims caller. */
export interface CreateClaimRequest {
  contentType: string;
}

/** Normalized identity details extracted from the API Gateway Cognito authorizer. */
export interface UserContext {
  subject: string;
  groups: string[];
}

/** Returns the signed-in subject and group names, or undefined when the token has no subject. */
export function getUserContext(event: APIGatewayProxyEvent): UserContext | undefined {
  const claims = event.requestContext.authorizer?.claims;
  const subject = claims?.sub;

  if (!subject) {
    return undefined;
  }

  return {
    subject,
    groups: parseGroups(claims["cognito:groups"]),
  };
}

/** Handles both JSON-array and comma/space separated group claims returned by authorizers. */
function parseGroups(value: unknown): string[] {
  if (Array.isArray(value)) {
    return value.filter((group): group is string => typeof group === "string");
  }

  if (typeof value !== "string" || value.length === 0) {
    return [];
  }

  try {
    const parsed: unknown = JSON.parse(value);
    if (Array.isArray(parsed)) {
      return parsed.filter((group): group is string => typeof group === "string");
    }
  } catch {
    // API Gateway may expose a string representation rather than a JSON array.
  }

  return value
    .split(/[\s,]+/)
    .map((group) => group.trim())
    .filter(Boolean);
}
