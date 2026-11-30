import type { APIGatewayProxyResult } from "aws-lambda";

// Builds the response object that API Gateway expects from a Lambda:
// { statusCode, headers, body } where body MUST be a string.
// Using one helper everywhere keeps responses consistent.
export function json(statusCode: number, body: unknown): APIGatewayProxyResult {
  return {
    statusCode,
    headers: {
      "Content-Type": "application/json",
      // Claim data is private, so tell browsers and proxies not to cache it.
      "Cache-Control": "no-store",
    },
    body: JSON.stringify(body), // turn the object into a JSON string
  };
}
