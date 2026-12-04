# Claims Platform

Serverless motor-insurance claims processing on AWS. Customers authenticate with Amazon Cognito, submit a claim through API Gateway, and upload a document to Amazon S3 using a presigned URL. An upload starts a Step Functions workflow that extracts document text, checks policy rules, and saves the result in DynamoDB.

The backend is implemented. `frontend/` is currently only a placeholder; there is no web UI to launch yet.

For a focused walkthrough from Terraform initialization through the live demo, see [docs/demo-guide.md](docs/demo-guide.md).

## Architecture

1. A Cognito-authenticated customer calls `POST /claims`.
2. The API stores the claim in DynamoDB and returns a claim ID and a presigned S3 upload URL.
3. The customer uploads a document directly to S3. The default `pdf` mode accepts PDFs with embedded selectable text.
4. S3/EventBridge starts the Step Functions workflow. Lambda extracts document text and evaluates the policy, document, duplicate, and amount checks.
5. The customer checks progress with `GET /claims/{id}`. Customers can read their own claims; users in the `adjuster` group can read any claim.

The workflow uses synthetic policies `POL-1001` and `POL-2002` for the sample scenarios. See [docs/compliance-mapping.md](docs/compliance-mapping.md) for the security-control map.

### Text extraction modes

The default `text_extraction_mode = "pdf"` uses the open-source `unpdf` library (pure JavaScript, no native add-ons) inside Lambda. It does not call Textract, so the demo can process PDFs that already contain selectable text without enabling Textract for the AWS account. Scanned PDFs and image uploads need OCR and are not supported in this mode; scanned PDFs without embedded text are rejected as unreadable.

If Textract is enabled for your account later, switch modes when applying Terraform:

```bash
terraform -chdir=infra apply -var="text_extraction_mode=textract"
```

Textract mode accepts PDF, JPEG, and PNG uploads. Return to the local PDF parser with `-var="text_extraction_mode=pdf"` or set `text_extraction_mode = "pdf"` in a local `infra/terraform.tfvars` file. The parser avoids Textract usage; other AWS resources can still incur charges.

## Requirements

- Node.js 22 and npm (the PDF text reader needs Node 22, and the Lambdas use the `nodejs22.x` runtime)
- Terraform 1.10 or later
- AWS CLI v2, configured with credentials for the AWS account and permissions to create the resources below
- Bash, `curl`, and standard Unix tools to run the live scenario script (Git Bash, WSL, Linux, or macOS)

The Terraform defaults use `us-east-2`. The AWS provider uses the credentials/profile selected by your AWS CLI environment.

## Run checks locally

From the repository root, install dependencies and run the Lambda unit tests, type checker, and bundle build:

```powershell
Push-Location services
npm ci
npm test
npm run typecheck
npm run build
Pop-Location
```

`npm run build` writes deployable Lambda bundles to `services/dist/`. Terraform expects these bundles before planning or applying the infrastructure. The generated directory is ignored by Git.

## The automated pipeline

Everything runs from GitHub Actions, with no manual steps. A push to `main` or `master` (or a click on **Run workflow** in the Actions tab) runs `.github/workflows/pipeline.yml`:

1. **Unit tests**: `npm ci`, type check, tests and the Lambda build. No AWS needed.
2. **Terraform checks**: `terraform validate` on every folder, plus a Checkov scan (findings are reported, not blocking).
3. **Bootstrap**: creates the S3 bucket that holds Terraform state.
4. **Infra**: deploys the whole stack.
5. **Tests against the live stack**: creates test users in Cognito, runs `scripts/run-scenarios.sh` (claims through the whole workflow) and `scripts/run-access-checks.sh` (who may read what).
6. **Destroy**: tears down the stack, then the state bucket.

The destroy steps run even when a test fails, and a failed run prints diagnostics first, because destroying the stack deletes its logs. The state bucket is destroyed only if the stack was destroyed successfully, so a failed teardown never loses track of what still exists. If a run crashes or is cancelled anyway, the next run (or the **cleanup** workflow) removes whatever it left behind.

Pull requests run only steps 1 and 2. They never touch AWS. Only one full run happens at a time, and a run in progress is never cancelled, because that would skip the teardown. A docs-only push (`*.md` or `docs/`) doesn't start a run.

A run takes roughly 10 to 15 minutes. Everything it creates is destroyed at the end, so you pay only for the minutes the resources exist. Workflow logs of a public repository are public: the AWS account ID is masked automatically, and the test data is synthetic.

### One-time setup

GitHub has to log in to AWS before it can create anything, so one login role must exist outside the pipeline's create-and-destroy cycle. It is created by `identity/` and is never destroyed by the pipeline.

1. **You already have a shared GitHub login role** (yours is `gitaction-terraform-oidc`, used by all your OIDC projects): you don't need `identity/`. Two things have to be true: the secret `AWS_ROLE_ARN` holds that role's ARN, and the role's trust policy lists this repository's branches. This script adds them. It only ever **adds** entries and never removes or replaces any, so your other projects keep working. It saves a backup of the old policy in your home folder, and it changes nothing if the role already allows this repository:

```bash
DRY_RUN=1 bash scripts/update-login-role-trust.sh   # optional: show what would change, change nothing
bash scripts/update-login-role-trust.sh             # add the main and master branches
bash scripts/update-login-role-trust.sh master      # or name the branches yourself
```

   It ends by printing the role's ARN, which is the value for the `AWS_ROLE_ARN` secret. Use `ROLE_NAME=<name>` if your role has a different name.
2. **No shared role yet (a new AWS account):** run `identity/` once by hand, then save its output as the `AWS_ROLE_ARN` secret in GitHub (Settings > Secrets and variables > Actions):

```bash
terraform -chdir=identity init
terraform -chdir=identity apply
terraform -chdir=identity output -raw github_deploy_role_arn
```

The role trusts only runs on the branches in `github_branches` (default `main` and `master`) of `simonpetercloud/serverless-project`. Change `github_org`, `github_repo` and `github_branches` in `identity/02-variables.tf` for another repository. It has `AdministratorAccess` because the pipeline creates IAM roles; narrow it for anything beyond a demo. Keep `identity/terraform.tfstate`, which tracks the role.

### Removing an old permanent stack

Before the pipeline was automated, the stack was deployed once and left running, with its state in a bucket named `claims-platform-tfstate-<account-id>`. That stack uses the same resource names as a pipeline run, so remove it once: **Actions > cleanup > Run workflow**, and enter that bucket name. The cleanup workflow destroys the stack and then deletes the bucket. Leave the box blank to remove only leftovers from crashed pipeline runs.

## Run it by hand (optional)

The pipeline is the supported way to deploy. These are the same steps it runs, for debugging from your own machine. You need AWS CLI credentials with permission to create the resources.

```bash
aws sts get-caller-identity                       # confirm which account you are about to change

# 1. The state bucket (named claims-platform-tfstate-<account-id>-local)
terraform -chdir=bootstrap init
terraform -chdir=bootstrap apply

# 2. Build the Lambda bundles, then deploy the stack
( cd services && npm ci && npm run build )
STATE_BUCKET="$(terraform -chdir=bootstrap output -raw state_bucket_name)"
terraform -chdir=infra init -reconfigure -backend-config="bucket=$STATE_BUCKET"
terraform -chdir=infra apply

# 3. Test it (see the next section), then tear it down. Destroy infra FIRST.
terraform -chdir=infra destroy
terraform -chdir=bootstrap destroy
```

The upload bucket is configured with `force_destroy = true`, so destroying the stack also deletes any uploaded documents, and the state bucket is emptied the same way. Destroy the stack before the state bucket: the bucket holds the record of what exists.

## Test the deployed API end to end

The pipeline runs these tests for you on every push. To run them by hand against a deployed stack, use the steps below. The unit tests do not require AWS. The scenario test does: it creates claims, uploads sample documents, and waits for the live workflow to finish. Run it only against a test deployment and test Cognito account.

### 1. Create or refresh sample documents

The synthetic PDFs are in `scripts/sample-docs/` and can be opened in any PDF viewer for a demo. To regenerate all six readable documents and the intentionally corrupt PDF from the project root:

```bash
node scripts/make-test-pdfs.mjs
```

| File | Submitted claim | Expected result |
|---|---|---|
| `valid.pdf` | `POL-1001`, 2026-06-15, amount below NGN 1,000,000 | `approved / all_checks_passed` |
| `missing-policy.pdf` | `POL-1001`; document omits the policy number | `manual_review / policy_number_not_in_document` |
| `high-value.pdf` | `POL-1001`, amount above NGN 1,000,000 | `manual_review / amount_over_threshold` |
| `unknown-policy.pdf` | `POL-9999`, not in the seeded policy table | `rejected / policy_not_found` |
| `outside-policy-period.pdf` | `POL-1001`, incident date 2025-03-01 | `rejected / incident_outside_policy_period` |
| `expired-policy.pdf` | `POL-2002`, incident date 2026-06-15 | `rejected / incident_outside_policy_period` |
| `corrupt.pdf` | Not a valid PDF | `rejected / document_unreadable` |

### 2. Get an ID token for a test customer

Open Git Bash, WSL, Linux, or macOS Bash at the repository root. Set up a test user once; use an email address you control and a password that meets the Cognito policy (at least 12 characters, with uppercase, lowercase, a number, and a symbol). The AWS CLI must have permission to administer the user pool.

```bash
export AWS_REGION=us-east-2
POOL_ID="$(terraform -chdir=infra output -raw user_pool_id)"
CLIENT_ID="$(terraform -chdir=infra output -raw user_pool_client_id)"
EMAIL="claims-test@example.com" # replace with your test email

read -rsp "Test user password: " TEST_PASSWORD
printf '\n'

# Run this once for a new test user. If the user already exists, skip this command.
aws cognito-idp admin-create-user \
  --region "$AWS_REGION" \
  --user-pool-id "$POOL_ID" \
  --username "$EMAIL" \
  --message-action SUPPRESS \
  --user-attributes "Name=email,Value=$EMAIL" "Name=email_verified,Value=true"

aws cognito-idp admin-set-user-password \
  --region "$AWS_REGION" \
  --user-pool-id "$POOL_ID" \
  --username "$EMAIL" \
  --password "$TEST_PASSWORD" \
  --permanent

TOKEN_A="$(aws cognito-idp initiate-auth \
  --region "$AWS_REGION" \
  --auth-flow USER_PASSWORD_AUTH \
  --client-id "$CLIENT_ID" \
  --auth-parameters "USERNAME=$EMAIL,PASSWORD=$TEST_PASSWORD" \
  --query 'AuthenticationResult.IdToken' \
  --output text)"

API="$(terraform -chdir=infra output -raw api_url)"
export API TOKEN_A
unset TEST_PASSWORD
```

Use a password without commas with the AWS CLI shorthand `--auth-parameters` format shown above. The API Gateway Cognito authorizer expects the **ID token** in `Authorization` (not the access token).

### 3. Run the scenarios

From the repository root in the same Bash session:

```bash
bash scripts/run-scenarios.sh
```

The script prints `PASS` or `FAIL` for each case and exits with a non-zero status if any case fails. It covers an approved claim, duplicate submission, missing policy, missing policy number in the document, amount above the auto-approval limit, incident outside the policy dates, an expired policy, and an unreadable PDF. Each run creates records in DynamoDB and uploads files to S3. With the default PDF mode, these scenarios use the local parser and do not call Textract.

### 4. Run the access-control checks

`scripts/run-access-checks.sh` checks who may do what through the deployed API: a request with no token is refused (401), a customer reads their own claim (200), a different customer gets a 404, an adjuster can read any claim, and bad input is rejected (400). It needs three tokens. `scripts/ci-login.sh` creates three throwaway users and logs them in; by hand, load the tokens with:

```bash
export POOL_ID="$(terraform -chdir=infra output -raw user_pool_id)"
export CLIENT_ID="$(terraform -chdir=infra output -raw user_pool_client_id)"
export API="$(terraform -chdir=infra output -raw api_url)"
eval "$(bash scripts/ci-login.sh)"
bash scripts/run-access-checks.sh
```

## Useful outputs and logs

```powershell
terraform -chdir=infra output
```

Lambda logs are in CloudWatch Logs under `/aws/lambda/claims-platform-dev-*`. Step Functions execution history shows each workflow step and its result.

## State and local files

Terraform state can contain sensitive infrastructure data. Do not commit state files or real `*.tfvars` files; `.gitignore` excludes them. In the pipeline, state lives in a bucket that exists only for the length of the run. The one state file worth keeping is `identity/terraform.tfstate`, if you ran `identity/` yourself. If an old `bootstrap/terraform.tfstate` is still on your machine, from before the GitHub login role moved to `identity/`, delete it: bootstrap no longer manages that role, so applying with the old state could try to destroy it.
