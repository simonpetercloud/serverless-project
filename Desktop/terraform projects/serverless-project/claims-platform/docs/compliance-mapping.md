# Phase 1 security and compliance mapping

This is an implementation checklist for the current starter, not an audit, certification, or statement that the system meets a particular regulatory standard. The applicable controls and evidence need review against the project's actual obligations.

| Control area | Current implementation | Evidence in this project | Status / remaining work |
| --- | --- | --- | --- |
| Authentication | Cognito user pool authorizer protects POST and GET routes. | `infra/cognito.tf`, `infra/apigw.tf` | Implemented for API requests. Configure account lifecycle, support process, MFA, and production sign-in policy before launch. |
| Role-based access | `customer` group can create claims; `adjuster` group can read any claim. | `services/create-claim/src/handler.ts`, `services/get-claim/src/handler.ts`, `infra/cognito.tf` | Implemented for the two routes. No adjuster approval/rejection route exists yet. |
| Claim ownership | The get handler compares the Cognito subject to `customerId`; a non-owner gets the same 404 as a missing claim. | `services/get-claim/src/handler.ts` and its tests | Implemented. Add list-query ownership checks when the customer GSI is exposed through an API. |
| Least privilege for application code | Separate roles permit create vs. get operations; S3 access is limited to the uploads prefix. | `infra/iam.tf` | Implemented for Lambda runtime roles. Review generated IAM policies and Checkov findings before production. |
| CI identity | GitHub exchanges an OIDC token for short-lived AWS credentials; trust is limited to a repository branch and a named environment. | `bootstrap/main.tf`, `.github/workflows/deploy.yml` | Implemented. Configure the GitHub `dev` environment and required reviewers if manual approval is required. No AWS role is granted to pull-request jobs. |
| Encryption at rest | S3 objects and DynamoDB table use a rotating customer managed KMS key. S3 also has default KMS encryption and bucket keys. | `infra/kms.tf`, `infra/s3.tf`, `infra/dynamodb.tf` | Implemented. KMS key storage and requests can incur charges; define key deletion and recovery procedures. |
| Encryption in transit | S3 bucket policy denies insecure transport; API Gateway uses its AWS HTTPS endpoint. | `infra/s3.tf`, `infra/apigw.tf` | Implemented for these paths. Add a custom domain and managed certificate if a stable branded endpoint is needed. |
| Presigned upload control | URL is limited to a generated key, uses a 15-minute default, requires KMS headers, and only accepts three content types. | `services/create-claim/src/handler.ts`, `infra/s3.tf`, `infra/variables.tf` | Partial. PUT URLs can be reused until expiry and PUT size is not capped. Add size enforcement, upload completion validation, and idempotency before production. |
| Browser origin control | API and S3 CORS allow one configured frontend origin. | `infra/apigw.tf`, `infra/s3.tf`, `infra/variables.tf` | Implemented for the configured origin. Replace localhost with the exact deployed origin before hosting a UI. |
| Data integrity and recovery | S3 versioning and DynamoDB point-in-time recovery are enabled. | `infra/s3.tf`, `infra/dynamodb.tf` | Enabled. No backup restore exercise, claim retention schedule, or deletion workflow is included. |
| Application logs | Lambda log groups have configured retention and each function has log-stream-only write permissions. | `infra/iam.tf`, handler files | Basic logging is implemented. API Gateway access logs, metric alarms, alert routing, and audit review are not configured. Avoid adding claim documents, tokens, or personal information to log messages. |
| Infrastructure scanning | Checkov scans Terraform in GitHub Actions. | `.github/workflows/deploy.yml` | Present but advisory because `soft_fail` is enabled. Review findings and establish explicit exceptions before making it blocking. |
| Audit trail | AWS control-plane activity is not configured as a project trail. | Planned for Phase 4 | Add CloudTrail, protect the trail destination, consider S3 data events for document access, and test Athena queries for claim access investigations. |
| Sensitive-data discovery | Macie is not enabled. | Planned for Phase 4 | Review pricing and data scope before enabling; Macie can incur ongoing charges after its trial. |
| Document processing safety | No file parser, OCR, malware scan, or workflow consumes the S3 object yet. | Planned for Phases 2–4 | Validate actual object size and format, add malware/sensitive-data controls as appropriate, and make processing idempotent before business use. |
| Compliance evidence | This table records design intent only. | This file | Not certification evidence. Map each required control to an owner, test, artifact, and review interval for the selected framework. |

## Suggested evidence to collect later

- Terraform plan/apply records and the pinned provider lock file.
- Cognito group membership/change records and API authorization tests.
- CloudTrail trail configuration, integrity validation, and sample access-query output.
- KMS key policy review, rotation status, and recovery/deletion procedure.
- Backup restoration results for a table item and a versioned upload object.
- S3 upload size/type rejection evidence and an end-to-end processing trace.
- Checkov report with reviewed findings, accepted exceptions, and remediation owners.
