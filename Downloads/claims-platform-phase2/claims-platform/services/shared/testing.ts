import type { APIGatewayProxyEvent } from "aws-lambda";

// Test helper (not deployed). Builds a fake API Gateway request so tests don't
// need to write out the full event by hand.
interface EventOptions {
  sub?: string | null; // the caller's ID; pass null to simulate "not logged in"
  groups?: string; // e.g. "adjuster" or "[customer adjuster]"
  body?: unknown; // the JSON body to send
  id?: string; // the {id} part of /claims/{id}
}

export function makeEvent(opts: EventOptions = {}): APIGatewayProxyEvent {
  const claims: Record<string, string> = {};
  if (opts.sub !== null) claims.sub = opts.sub ?? "user-1";
  if (opts.groups) claims["cognito:groups"] = opts.groups;

  // "as unknown as" is a TypeScript escape hatch: a real event has dozens of
  // fields, and the tests only need these few.
  return {
    body: opts.body === undefined ? null : JSON.stringify(opts.body),
    pathParameters: opts.id ? { id: opts.id } : null,
    requestContext: { authorizer: { claims } },
  } as unknown as APIGatewayProxyEvent;
}
