# Compliance mapping

| Control | Where | Principle it supports |
|---|---|---|
| Customer-managed KMS key with rotation | infra/04_kms.tf | Confidentiality, encryption at rest |
| TLS-only bucket policy | infra/06_s3.tf | Encryption in transit |
| Per-Lambda least-privilege IAM roles | infra/09_iam.tf | Access control |
| Ownership check on GET /claims/{id} | services/get-claim | Access control, data isolation |
| Point-in-time recovery on claims table | infra/07_dynamodb.tf | Availability, integrity |
