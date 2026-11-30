import type { APIGatewayProxyEvent } from "aws-lambda";

// The Cognito group whose members may read ANY claim.
export const ADJUSTER_GROUP = "adjuster";

// Who is making the request.
export interface Caller {
  sub: string; // Cognito's unique, permanent ID for the user
  groups: string[]; // e.g. ["customer"] or ["adjuster"]
}

// Works out who the caller is from the request.
//
// API Gateway has ALREADY verified the Cognito token before our code runs. It
// copies the token's claims onto event.requestContext.authorizer.claims, so we
// can trust them without checking the token ourselves.
//
// "cognito:groups" arrives as a single string, e.g. "adjuster" or
// "[customer adjuster]", so we have to split it into a list.
export function getCaller(event: APIGatewayProxyEvent): Caller | null {
  const claims = event.requestContext?.authorizer?.claims as Record<string, string> | undefined;
  if (!claims?.sub) return null; // no verified identity on the request

  const raw = claims["cognito:groups"] ?? "";
  const groups = raw
    .replace(/[\[\]]/g, "") // drop the square brackets
    .split(/[\s,]+/) // split on spaces or commas
    .filter(Boolean); // drop empty pieces

  return { sub: claims.sub, groups };
}

export function isAdjuster(caller: Caller): boolean {
  return caller.groups.includes(ADJUSTER_GROUP);
}
