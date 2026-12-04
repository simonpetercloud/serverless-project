// Adds GitHub "subjects" to an IAM role's trust policy WITHOUT removing anything.
// Used by scripts/update-login-role-trust.sh. Needs only Node, no packages.
//
//   node scripts/merge-trust-policy.mjs <current-policy.json> <updated-policy.json> <subject> [<subject> ...]
//
// A "subject" says which GitHub run may log in, for example
//   repo:simonpetercloud/serverless-project:ref:refs/heads/master
//
// Exit codes:
//   0   the policy needed changes; the full updated policy was written to <updated-policy.json>
//   10  every subject is already allowed; nothing to change, nothing written
//   1   the policy can't be changed safely (the reason is printed); nothing written
import { readFileSync, writeFileSync } from "node:fs";

const SUB_KEY = "token.actions.githubusercontent.com:sub";
const OIDC_HOST = "token.actions.githubusercontent.com";

// Only these operators are understood well enough to edit safely.
const LIKE_OPERATORS = ["StringLike", "ForAnyValue:StringLike"]; // * and ? are wildcards
const EXACT_OPERATORS = ["StringEquals", "ForAnyValue:StringEquals"]; // exact text only

const [, , currentPath, updatedPath, ...subjects] = process.argv;
if (!currentPath || !updatedPath || subjects.length === 0) {
  console.error("Usage: node merge-trust-policy.mjs <current.json> <updated.json> <subject> [<subject> ...]");
  process.exit(1);
}

function fail(message) {
  console.error(message);
  process.exit(1);
}

// Does an IAM StringLike pattern match a value? "*" is any run of characters, "?" is one character.
function globMatches(pattern, value) {
  const escaped = pattern.replace(/[.+^${}()|[\]\\]/g, "\\$&").replace(/\*/g, ".*").replace(/\?/g, ".");
  return new RegExp(`^${escaped}$`).test(value);
}

const asList = (value) => (Array.isArray(value) ? value : [value]);

let policy;
try {
  policy = JSON.parse(readFileSync(currentPath, "utf8").replace(/^\uFEFF/, ""));
} catch (error) {
  fail(`Could not read the current trust policy as JSON: ${error.message}`);
}

const statements = asList(policy.Statement ?? []);

// The statements that let GitHub's token service assume the role.
const githubStatements = statements.filter((statement) => {
  if (statement.Effect !== "Allow") return false;
  const federated = statement.Principal?.Federated;
  return federated !== undefined && asList(federated).some((arn) => String(arn).includes(OIDC_HOST));
});

if (githubStatements.length === 0) {
  fail(
    "This role does not trust GitHub's OIDC provider, so it is not a GitHub login role.\n" +
      "Check the role name (ROLE_NAME) and try again. Nothing was changed.",
  );
}

// Finds the condition (operator + values) that restricts the subject, if the statement has one.
function subCondition(statement) {
  for (const [operator, condition] of Object.entries(statement.Condition ?? {})) {
    if (condition && Object.hasOwn(condition, SUB_KEY)) return { operator, condition };
  }
  return null;
}

// Is this subject already allowed, and by what?
function allowedBy(subject) {
  for (const statement of githubStatements) {
    const found = subCondition(statement);
    if (!found) return "a statement with no repository restriction at all";
    const patterns = asList(found.condition[SUB_KEY]).map(String);
    if (LIKE_OPERATORS.includes(found.operator)) {
      const match = patterns.find((pattern) => globMatches(pattern, subject));
      if (match) return `the existing entry "${match}"`;
    } else if (EXACT_OPERATORS.includes(found.operator)) {
      if (patterns.includes(subject)) return `the existing entry "${subject}"`;
    }
  }
  return null;
}

const missing = [];
for (const subject of subjects) {
  const reason = allowedBy(subject);
  if (reason) console.log(`Already allowed: ${subject}\n    by ${reason}`);
  else missing.push(subject);
}

if (missing.length === 0) {
  console.log("\nNothing to change.");
  process.exit(10);
}

// Add the missing subjects to the first GitHub statement that has a subject condition.
const target = githubStatements.map((statement) => ({ statement, found: subCondition(statement) })).find((entry) => entry.found);
if (!target) {
  fail("Could not find where to add the repository: no GitHub statement has a subject condition. Nothing was changed.");
}
const { operator, condition } = target.found;
if (![...LIKE_OPERATORS, ...EXACT_OPERATORS].includes(operator)) {
  fail(
    `The role restricts the subject with the operator "${operator}", which this script does not edit.\n` +
      "Add the repository by hand in the IAM console instead. Nothing was changed.",
  );
}

const updated = [...asList(condition[SUB_KEY]), ...missing]; // existing entries first, untouched
condition[SUB_KEY] = updated;

writeFileSync(updatedPath, `${JSON.stringify(policy, null, 2)}\n`);
for (const subject of missing) console.log(`Will add:        ${subject}`);
console.log(`\nKeeping the ${updated.length - missing.length} entr${updated.length - missing.length === 1 ? "y" : "ies"} that were already there.`);
process.exit(0);
