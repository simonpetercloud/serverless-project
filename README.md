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

- Node.js 22 and npm (the PDF reader needs Node 22; Lambda uses the nodejs22.x runtime)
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

## Deploy to AWS manually

### 1. Check AWS credentials

Configure an AWS CLI profile or SSO session, then confirm the account and identity before creating resources:

```powershell
aws sts get-caller-identity
```

### 2. Create the Terraform state bucket and GitHub deployment role

The bootstrap stack runs once before the main infrastructure. From the repository root:

```powershell
terraform -chdir=bootstrap init
terraform -chdir=bootstrap plan
terraform -chdir=bootstrap apply
```

Bootstrap creates an encrypted, versioned S3 bucket for Terraform state and a GitHub Actions OIDC role. Its default `deploy_role_policy_arn` is `AdministratorAccess`; review and narrow that policy before using this setup for production.

The state bucket name includes your AWS account ID. Read the actual name:

```powershell
terraform -chdir=bootstrap output -raw state_bucket_name
```

Before initializing the main stack, make sure the `bucket` value in [infra/01-backend.tf](infra/01-backend.tf) matches that output. The file currently contains a fixed account-specific bucket name. The backend region is `us-east-2`.

### 3. Build the Lambda code and deploy the main stack

```powershell
Push-Location services
npm ci
npm run build
Pop-Location

terraform -chdir=infra init
terraform -chdir=infra validate
terraform -chdir=infra plan
terraform -chdir=infra apply
```

Review the plan before applying. The stack creates Cognito, API Gateway, Lambda, DynamoDB, S3, KMS, EventBridge, and Step Functions resources. The API stage defaults to `dev`.

Get the API URL and the Cognito IDs after the apply:

```powershell
terraform -chdir=infra output -raw api_url
terraform -chdir=infra output -raw user_pool_id
terraform -chdir=infra output -raw user_pool_client_id
```

The upload bucket is configured with `force_destroy = true`; destroying the infra stack can delete uploaded claim documents. The bootstrap state bucket has a `prevent_destroy` safeguard.

## Deploy with GitHub Actions

The workflow in `.github/workflows/deploy.yml` runs on pull requests to `main` and pushes to `main`:

- The test job runs `npm ci`, type checking, unit tests, and the Lambda build.
- The security job runs Checkov against `infra/` (findings are currently soft-fail).
- The plan job authenticates to AWS through OIDC and runs `terraform plan`.
- A push to `main` also runs `terraform apply -auto-approve` in the `dev` GitHub environment. Configure environment protection rules if you want a manual approval gate.

The bootstrap defaults target `simonpetercloud/serverless-project`. If bootstrap was already applied with different values, run its plan and apply again so the IAM trust policy is updated. For a fork or another repository, change `github_org` and `github_repo` in `bootstrap/02-variables.tf` first. Then add the bootstrap role ARN as the repository Actions secret `AWS_ROLE_ARN`:

```powershell
terraform -chdir=bootstrap output -raw github_deploy_role_arn
```

Create or configure the GitHub `dev` environment used by the workflow. The role trust policy is restricted to pull requests, the `main` branch, and that environment.

## Test the deployed API end to end

The unit tests do not require AWS. The following scenario test does: it creates claims, uploads sample documents, and waits for the live workflow to finish. Run it only against a test deployment and test Cognito account.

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

## Useful outputs and logs

```powershell
terraform -chdir=infra output
```

Lambda logs are in CloudWatch Logs under `/aws/lambda/claims-platform-dev-*`. Step Functions execution history shows each workflow step and its result.

## State and local files

Terraform state can contain sensitive infrastructure data. Do not commit state files or real `*.tfvars` files; `.gitignore` excludes them. Keep the bootstrap state file safe because it tracks the state bucket and OIDC role created before remote state exists.
