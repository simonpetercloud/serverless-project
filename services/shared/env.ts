// Reads an environment variable and fails loudly if it is missing.
// The environment variables are set in infra/10-lambda.tf. Failing early with a
// clear message is better than a confusing "undefined" error deep in the code.
export function requireEnv(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`Missing environment variable: ${name}`);
  return value;
}
