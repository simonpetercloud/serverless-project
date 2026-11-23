# Claims Platform

Phase 1 starter for a secure claims upload API built with AWS, Terraform, and TypeScript Lambda functions. It gives a signed-in customer a claim ID and a short-lived S3 upload URL, then lets that customer read the claim status. A member of the `adjuster` group can read any claim.

The project folder is intended to be the root of its GitHub repository. GitHub only discovers Actions workflows under the repository-root `.github/workflows` directory. If you keep `claims-platform` nested inside another repository, move this folder to a repository of its own or move the workflow to the outer repository root and adjust its working paths.

## What is implemented

- Cognito user pool, public app client, and `customer` / `adjuster` groups.
- API Gateway REST API with a Cognito user pool authorizer, CORS preflight routes, and request throttling.
- `POST /claims` creates a `submitted` DynamoDB item and returns a 15-minute S3 PUT URL. The file type is restricted to PDF, JPEG, and PNG.
- `GET /claims/{claimId}` returns claim status to its owner or an adjuster. Another customer's claim returns the same 404 response as a nonexistent claim.
- Private, versioned S3 uploads and DynamoDB are encrypted with one rotating customer managed KMS key.
- Separate Lambda roles limit each function to the data operations it needs.
- GitHub Actions checks code on pull requests. Only pushes to `main` can assume the AWS role, create a Terraform plan, and apply that exact plan.

This is the first backend slice. Uploading a file does not yet start claim processing: the claim remains `submitted` until a later phase adds the S3 event, Step Functions, Textract, and validation workflow. SNS, an SQS dead-letter queue, adjuster approval callbacks, Macie, CloudTrail/Athena, and the React UI are future work.

## How a request moves through the system

```mermaid
flowchart LR
    Customer[Customer or adjuster] -->|Cognito token| Api[API Gateway REST API]
    Api -->|POST /claims| Create[Create-claim Lambda]
    Create -->|PutItem: submitted claim| Table[(DynamoDB claims table)]
    Create -->|presigned PUT URL| Customer
    Customer -->|HTTPS PUT with signed KMS headers| Uploads[(Private S3 uploads bucket)]
    Api -->|GET /claims/id| Get[Get-claim Lambda]
    Get -->|GetItem| Table
    Get -->|owner check or adjuster group| Api
    Kms[KMS customer managed key] -. encrypts .-> Table
    Kms -. encrypts .-> Uploads
    GitHub[GitHub Actions OIDC] -->|restricted deployment role| Terraform[Terraform infrastructure]
    Terraform --> Api
```

The returned upload URL is a bearer credential: anyone who gets it can upload to the one generated object key until it expires. The caller must send the exact headers returned in `uploadHeaders`. The API stores only claim metadata; the document bytes go directly from the caller to S3.

## Repository map

| Path | Purpose |
| --- | --- |
| `.github/workflows/deploy.yml` | Runs typecheck, unit tests, Lambda bundling, and Checkov. On `main`, it uses GitHub OIDC for Terraform plan/apply. Pull requests never receive AWS credentials. |
| `bootstrap/main.tf` | One-time local setup: versioned private state bucket, GitHub OIDC identity provider, restricted deployment role, and the role's permissions. The backend uses native S3 state locking; it does not create a DynamoDB lock table because Terraform's DynamoDB lock option is deprecated. |
| `bootstrap/variables.tf` | Region, project/environment naming, GitHub repository and branch, environment name, and role session settings for bootstrap. |
| `bootstrap/outputs.tf` | State bucket, state key, OIDC provider, and GitHub role values to copy into GitHub settings. |
| `infra/providers.tf` | Terraform/provider versions, AWS provider defaults, account lookup, and shared resource names. |
| `infra/backend.tf` | Declares the S3 backend. Bucket, key, and region are supplied to `terraform init`, because Terraform backend blocks cannot use normal input variables. |
| `infra/variables.tf` | Tunable infrastructure settings and validation, including region, names, URL lifetime, log retention, runtime, CORS origin, throttling, and deletion protection. |
| `infra/terraform.tfvars` | Non-secret development values. Change `frontend_origin` to the exact browser origin before deploying a UI. |
| `infra/kms.tf` | Rotating KMS key, account administration policy, Lambda key access, and alias. |
| `infra/s3.tf` | Private, versioned upload bucket with KMS encryption, TLS and encryption policy checks, and browser PUT CORS. |
| `infra/dynamodb.tf` | On-demand claims table, KMS encryption, point-in-time recovery, and customer/date index for a future customer claim list. |
| `infra/cognito.tf` | User pool, public app client, password policy, and customer/adjuster groups. |
| `infra/iam.tf` | Separate Lambda execution roles, per-function permissions, and bounded CloudWatch log groups. |
| `infra/lambda.tf` | Packages both built handlers as ZIPs and creates the Lambda functions with their environment settings. |
| `infra/apigw.tf` | REST API, Cognito authorizer, POST/GET routes, OPTIONS preflight routes, CORS responses, stage, throttling, and Lambda invoke permissions. |
| `infra/outputs.tf` | API URLs, table/bucket/key identifiers, and Cognito IDs for setup and manual testing. |
| `services/create-claim/src/handler.ts` | Validates customer group and file type, signs the S3 upload request, stores the submitted claim, and returns the URL and required headers. |
| `services/create-claim/test/handler.test.ts` | Unit cases for success, group denial, bad file type, and malformed input. AWS calls are mocked. |
| `services/get-claim/src/handler.ts` | Reads by claim ID, allows owners or adjusters, and hides another customer's claim behind a 404. |
| `services/get-claim/test/handler.test.ts` | Unit cases for owner access, cross-customer denial, adjuster access, missing records, and unauthenticated requests. |
| `services/shared/dynamo.ts` | Reused DynamoDB DocumentClient and claim get/put operations. |
| `services/shared/response.ts` | Consistent JSON and CORS headers for Lambda proxy responses. |
| `services/shared/types.ts` | Claim and request types plus Cognito subject/group extraction. |
| `services/package.json` | Node scripts and direct SDK/build/test/type dependencies. |
| `services/package-lock.json` | Exact npm dependency resolution used by `npm ci`. |
| `services/tsconfig.json` | Strict TypeScript configuration for handlers and tests. |
| `services/esbuild.config.mjs` | Bundles each handler and AWS SDK dependencies to `services/dist/<function>/index.js`. |
| `services/vitest.config.ts` | Vitest discovery and Node test environment. |
| `frontend/.gitkeep` | Keeps the intentionally empty Phase 1 frontend directory in Git. |
| `docs/architecture.png` | Architecture diagram of the Phase 1 request and deployment paths. |
| `docs/compliance-mapping.md` | Maps implemented controls to evidence and lists controls still planned. This is not a compliance certification. |
| `.gitignore` | Excludes local dependencies, bundles, Terraform state/plans, generated ZIPs, and secrets. |
| `README.md` | This build guide, architecture overview, operation notes, and file reference. |

Terraform generates `.terraform.lock.hcl` on first init. Commit both `bootstrap/.terraform.lock.hcl` and `infra/.terraform.lock.hcl` so local bootstrap and CI use pinned provider selections.

### Reading the configuration files

Inline comments now explain the Terraform resources, Lambda functions, tests, build configuration, and workflow jobs. `package.json` and `package-lock.json` stay strict JSON because JSON does not allow comments; their purpose is described above. The package scripts are `build` (bundle both handlers), `test` (run Vitest), and `typecheck` (run TypeScript without emitting files). The lock file is generated by npm and should be updated through npm rather than edited by hand. The PNG and `.gitkeep` are assets/markers rather than source code.

## Prerequisites

- An AWS account and an AWS CLI profile with permission to create the bootstrap resources and IAM policies. Use an administrator or a dedicated bootstrap operator for the one-time setup; the resulting GitHub role is narrower.
- Terraform 1.10 or later.
- Node.js 24 and npm.
- A GitHub repository whose root is this project directory.

Do not commit AWS keys, passwords, Terraform state, plan files, or `.env` files. The CI deployment uses OIDC and short-lived role credentials; it does not need a stored AWS access key.

## Build and deploy

### 1. Create the remote state bucket and GitHub role

Run this once from a local shell with AWS credentials configured. Replace the repository name with your actual GitHub `owner/repository`:

```sh
cd bootstrap
terraform init
terraform apply -var="github_repository=OWNER/REPOSITORY" -var="aws_region=us-east-2"
```

The bootstrap state stays local in `bootstrap/terraform.tfstate`; protect it and back it up. Keep the state bucket until the main infrastructure has been decommissioned or its state has been deliberately migrated. The generated main state is stored remotely in the versioned S3 bucket. If your AWS account already has the GitHub Actions OIDC provider, import it into this bootstrap state before applying rather than trying to create a duplicate provider.

Copy bootstrap outputs into GitHub repository settings:

| Setting | Value |
| --- | --- |
| Actions secret `AWS_ROLE_ARN` | `terraform output -raw github_deployment_role_arn` |
| Actions variable `AWS_REGION` | `terraform output -raw state_region` |
| Actions variable `TF_STATE_BUCKET` | `terraform output -raw state_bucket_name` |
| Actions variable `TF_STATE_KEY` | `terraform output -raw state_key` |

Create a GitHub Actions environment named `dev`. Add required reviewers if you want a human approval before the apply job; declaring an environment in YAML does not create an approval gate by itself. The bootstrap role trust permits only the configured `main` branch and this environment. Pull requests run checks without AWS access.

### 2. Configure and deploy Phase 1

Review `infra/terraform.tfvars`, especially the AWS region and `frontend_origin`. Then commit and push to `main`. The workflow runs typecheck, tests, bundling, and Checkov. If they pass, it creates a plan; after the `dev` environment gate (if configured), it applies the same plan artifact.

For a local backend initialization, use the values from bootstrap:

```sh
cd infra
terraform init \
  -backend-config="bucket=YOUR_STATE_BUCKET" \
  -backend-config="key=claims-platform/dev/terraform.tfstate" \
  -backend-config="region=us-east-2" \
  -backend-config="use_lockfile=true"
```

Then build and create a plan:

```sh
cd ../services
npm ci
npm run typecheck
npm test
npm run build
cd ../infra
terraform plan
```

Review the plan before running `terraform apply`. The upload bucket is versioned and `uploads_bucket_force_destroy` is false; remove all object versions before destroying it. The claims table deletion protection defaults off for a disposable dev environment; enable it for retained environments.

### 3. Create a test user and assign a group

Create or confirm a user in the Cognito pool, then add the user to `customer`:

```sh
aws cognito-idp admin-add-user-to-group \
  --region us-east-2 \
  --user-pool-id YOUR_USER_POOL_ID \
  --username CUSTOMER_EMAIL \
  --group-name customer
```

An adjuster test user must be added to `adjuster`. A user can belong to both groups. `POST /claims` requires the customer group; `GET /claims/{claimId}` allows the owner or an adjuster.

### 4. Exercise the API

Get an ID token using the public Cognito client. `USER_PASSWORD_AUTH` is enabled for command-line/Postman development; use SRP or a suitable hosted sign-in flow for a browser application.

```sh
aws cognito-idp initiate-auth \
  --region us-east-2 \
  --client-id YOUR_APP_CLIENT_ID \
  --auth-flow USER_PASSWORD_AUTH \
  --auth-parameters USERNAME=CUSTOMER_EMAIL,PASSWORD='YOUR_PASSWORD' \
  --query 'AuthenticationResult.IdToken' \
  --output text
```

Create a claim (replace the endpoint and token with the Terraform outputs and your token):

```sh
curl -X POST "YOUR_API_URL/claims" \
  -H "Authorization: YOUR_ID_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"contentType":"application/pdf"}'
```

The response contains `claimId`, `uploadUrl`, and `uploadHeaders`. Use those exact headers for the direct S3 PUT:

```sh
curl -X PUT "PRESIGNED_UPLOAD_URL" \
  -H "Content-Type: application/pdf" \
  -H "x-amz-server-side-encryption: aws:kms" \
  -H "x-amz-server-side-encryption-aws-kms-key-id: YOUR_KMS_KEY_ARN" \
  --data-binary "@sample.pdf"
```

Read the status:

```sh
curl "YOUR_API_URL/claims/YOUR_CLAIM_ID" \
  -H "Authorization: YOUR_ID_TOKEN"
```

Try the same GET with a different customer's token. It should return 404. The claim ID is a UUID generated by the API; the filename supplied by a client is not used as an S3 key.

## Cost notes

The upload API can incur charges for API Gateway, Lambda, CloudWatch Logs, DynamoDB, S3 storage and requests, KMS, and Cognito. S3 object versions and DynamoDB point-in-time recovery retain data, so remove development data deliberately. `frontend_origin` does not turn on a front end.

Textract and Macie are **not enabled** by these files. The pasted plan places them in later phases. AWS pricing pages checked on 2026-11-23 report:

- Textract's new-customer free tier lasts three months, with monthly page limits varying by API and feature. For example, Detect Document Text includes up to 1,000 pages/month, while Forms/Tables analysis includes up to 100 pages/month. Textract charges by pages processed and the Region/API chosen. See [Amazon Textract pricing](https://aws.amazon.com/textract/pricing/).
- Macie offers a 30-day trial for automated sensitive data discovery up to 150 GB. Targeted discovery jobs are excluded from the trial; after it, charges depend on monitored buckets, object inventory, and data inspected. See [Amazon Macie pricing](https://aws.amazon.com/macie/pricing/).
- A customer managed KMS key has a $1/month key-storage charge, plus applicable request charges. This starter creates one key shared by the uploads bucket and claims table. See [AWS KMS pricing](https://aws.amazon.com/kms/pricing/).
- Cognito Lite and Essentials user pools currently have a 10,000 monthly active user free tier. SMS delivery is billed separately. See [Amazon Cognito pricing](https://aws.amazon.com/cognito/pricing/).

Pricing changes and varies by Region and feature. Recheck AWS's pricing pages and use the [AWS Pricing Calculator](https://calculator.aws/) for the intended workload before enabling paid processing or scanning.

## Later phases

| Phase | Planned work |
| --- | --- |
| 1 — Upload API | This repository's current scope: Cognito, API Gateway, two Lambdas, KMS, S3, and DynamoDB. |
| 2 — Processing | S3 event → EventBridge/Step Functions → Textract → extraction and claim validation → DynamoDB status update. Add idempotency and input size limits before production use. |
| 3 — Operations | Customer notification, retries and catches, SQS dead-letter queue, and adjuster callback route to resume a waiting workflow. |
| 4 — Security evidence | CloudTrail data events and Athena query examples, Macie configuration after cost review, and a reviewed compliance mapping. |
| 5 — Presentation | React front end, polished diagrams, and demo materials. |

## Operational and security boundaries

- Cognito authenticates callers. The Lambda also checks group membership and claim ownership; API Gateway authentication alone does not enforce claim-level ownership.
- The `adjuster` group can read any claim by ID, but list/search and approve/reject operations are not implemented yet.
- Presigned PUT URLs can be reused until expiration and overwrite the same object key. Add an upload completion/validation workflow and idempotency controls in Phase 2.
- The presigned PUT API restricts MIME type, but it does not enforce an upload byte-size limit. Add size enforcement (for example, a presigned POST policy or a later upload-validation step) before accepting untrusted production uploads.
- S3 uses KMS default encryption and the API signs the KMS headers explicitly. The Lambda response tells a browser which headers to send.
- S3 and DynamoDB data are encrypted and versioned/recoverable as configured, but this does not by itself satisfy a regulatory standard. The mapping file distinguishes implemented controls from missing evidence.
- Checkov currently reports findings without blocking the deployment (`soft_fail: true`). Review findings and change this to a blocking policy after the baseline exceptions are understood.
- This example does not configure a custom domain, WAF, CloudTrail trail, Macie, data retention/deletion schedule, backup testing, alarms, or a production approval policy.
