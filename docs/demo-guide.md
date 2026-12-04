# Demo and test walkthrough

This guide starts after you have cloned the repository and are working from its root folder. It covers local checks and a live AWS demo using the synthetic claim PDFs in `scripts/sample-docs/`.

> **You normally don't need this guide to deploy or test.** The GitHub Actions pipeline does it all on every push to `main`: it creates the state bucket, deploys the stack, runs the scenario and access-control tests, and destroys everything again (see the README, "The automated pipeline"). Use this guide to run the same steps by hand, for example to debug a failure or to keep a stack running for a live demo.
>
> `terraform init` downloads providers and connects Terraform to its state backend. It does not create the AWS resources. By hand, you still apply the bootstrap stack and the infra stack before the live API tests can run.

The project currently provides a backend API; it does not include a customer-facing web UI.

The default text extraction mode is `pdf`. It reads embedded selectable text from PDFs in the Lambda function and does not call Textract. It cannot read scanned PDFs or image uploads; those require OCR. If Textract becomes available for your account later, set `text_extraction_mode = "textract"` when applying Terraform.

## 1. Run local checks

These commands do not create AWS resources. In PowerShell, from the project root:

```powershell
Push-Location services
npm ci
npm test
npm run typecheck
npm run build
Pop-Location
```

The build creates `services/dist/`, which Terraform packages for Lambda. Build again after changing service code.

## 2. Confirm AWS access

Use an AWS profile or SSO session with permission to create the project's resources. Confirm the account before applying anything:

```powershell
aws sts get-caller-identity
```

The project defaults to `us-east-2`.

## 3. Create the Terraform state bucket (bootstrap)

From the project root:

```powershell
terraform -chdir=bootstrap init
terraform -chdir=bootstrap plan
terraform -chdir=bootstrap apply
```

Bootstrap creates one thing: the encrypted, versioned S3 bucket that holds the infra stack's Terraform state. By hand its name ends in `-local` (`claims-platform-tfstate-<account-id>-local`); in the pipeline it ends in the run ID, so every run gets its own bucket. The bucket is disposable: it has `force_destroy = true`, and you remove it at the end with `terraform -chdir=bootstrap destroy`.

The GitHub login role that bootstrap used to create now lives in `identity/`, outside the create-and-destroy cycle. You don't need to touch it unless you are setting up a new AWS account (see the README, "One-time setup").

Get the bucket name:

```powershell
terraform -chdir=bootstrap output -raw state_bucket_name
```

## 4. Initialize and apply the infra stack

The infra stack takes the state bucket name when it initializes (the backend block can't read variables). Build the Lambda bundles first, then initialize with the bucket from step 3, then plan and apply:

```powershell
Push-Location services
npm ci
npm run build
Pop-Location

terraform -chdir=infra init -reconfigure -backend-config="bucket=<state bucket name from step 3>"
terraform -chdir=infra validate
terraform -chdir=infra plan
terraform -chdir=infra apply
```

Applying infra creates the Cognito user pool, API, Lambda functions, DynamoDB tables, S3 upload bucket, KMS key, EventBridge rule, and Step Functions workflow. The apply can take several minutes.

Read the values needed by the API test:

```powershell
terraform -chdir=infra output -raw api_url
terraform -chdir=infra output -raw user_pool_id
terraform -chdir=infra output -raw user_pool_client_id
```

The `api_url` output already includes the `dev` API stage.

## 5. Open the demo claim documents

The PDFs are synthetic demo documents with fictional names and policy data. Open them from `scripts/sample-docs/`; regenerate them from the project root if needed:

```powershell
node scripts/make-test-pdfs.mjs
```

| Document | What it demonstrates |
|---|---|
| `valid.pdf` | Active policy and a policy number found in the document |
| `missing-policy.pdf` | The submitted policy number is absent from the document; manual review |
| `high-value.pdf` | High-value claim; manual review |
| `unknown-policy.pdf` | Policy `POL-9999` is not in the seeded table; rejection |
| `outside-policy-period.pdf` | `POL-1001` incident date falls before coverage; rejection |
| `expired-policy.pdf` | `POL-2002` incident date falls after coverage; rejection |
| `corrupt.pdf` | Invalid PDF; unreadable-document rejection |

The test runner uses these PDFs and submits the matching claim details automatically. In the default PDF mode, documents must contain embedded selectable text; scanned documents and images require Textract OCR.

## 6. Create a test customer and get an ID token

Run this section in Git Bash, WSL, Linux, or macOS Bash from the project root. You need AWS CLI permissions to administer the Cognito user pool. Replace the example email with an address you control. If you already created this test user, skip `admin-create-user` and keep using that account.

```bash
export AWS_REGION=us-east-2
POOL_ID="$(terraform -chdir=infra output -raw user_pool_id)"
CLIENT_ID="$(terraform -chdir=infra output -raw user_pool_client_id)"
EMAIL="claims-test@example.com" # replace with your test email

read -rsp "Test user password: " TEST_PASSWORD
printf '\n'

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

Choose a password with at least 12 characters, including uppercase, lowercase, a number, and a symbol. Avoid commas because the AWS CLI shorthand used for `--auth-parameters` treats commas as separators. The API expects the Cognito **ID token** in the `Authorization` header; the script sends it without a `Bearer` prefix.

## 7. Run the live scenarios

Still in the same Bash session and at the project root:

```bash
bash scripts/run-scenarios.sh
```

The script creates eight claims, uploads the PDFs using their presigned URLs, polls each claim until it finishes, and prints the expected status and reason. A successful run ends with `Failed: 0` and exits with status `0`.

Each run writes claim records to DynamoDB and documents to S3, and invokes the configured text extractor and Step Functions. In the default `pdf` mode, no Textract call is made. The local parser requires a PDF with embedded selectable text. The parser avoids Textract usage; other AWS resources can still incur charges. The script generates a random amount so repeated runs do not make the valid claim look like a duplicate.

## 8. If a scenario does not finish

- A `401` usually means the token is missing, expired, or is an access token instead of an ID token. Sign in again and reset `TOKEN_A`.
- If the script reports that it cannot create a claim, check the API URL, token, API Gateway authorizer, and Lambda logs.
- If a claim remains `submitted` or `processing` after the script's 60-second poll, inspect the Step Functions execution history and the Lambda log groups in CloudWatch.
- Confirm the upload used `Content-Type: application/pdf`; the presigned URL is signed for that content type.

## Cost and cleanup note

The live demo uses AWS services that may incur charges, so destroy what you create. Destroy the infra stack FIRST and the state bucket second, because the bucket holds the record of what exists:

```powershell
terraform -chdir=infra destroy
terraform -chdir=bootstrap destroy
```

`infra/07-s3.tf` sets `force_destroy = true`, so destroying the infra stack also deletes any uploaded demo documents. The pipeline does all of this automatically at the end of every run, and its **cleanup** workflow can remove a stack you forgot about (Actions > cleanup > Run workflow).
