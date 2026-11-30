# Claims Platform

Serverless motor-insurance claims processing on AWS. Phase 1: upload API, Cognito auth, DynamoDB, S3, KMS.

See docs/ for the architecture and compliance mapping.

## Terraform order

Run the Terraform stacks in this order:

1. `bootstrap/` creates the remote state bucket and GitHub Actions deployment role.
2. `infra/` creates the claims platform, using the state bucket from `bootstrap/`.

The numbered `.tf` files show the intended setup sequence within each folder. Terraform still creates resources according to their dependencies.