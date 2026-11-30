# Compliance mapping

| Control | Where | Principle it supports |
|---|---|---|
| Customer-managed KMS key with rotation | infra/05-kms.tf | Confidentiality, encryption at rest |
| TLS-only bucket policy | infra/07-s3.tf | Encryption in transit |
| Per-Lambda least-privilege IAM roles | infra/09-iam.tf | Access control |
| Ownership check on GET /claims/{id} | services/get-claim | Access control, data isolation |
| Point-in-time recovery on claims table | infra/06-dynamodb.tf | Availability, integrity |
