# Claims Platform

Serverless motor-insurance claims processing on AWS. Phase 1: upload API, Cognito auth, DynamoDB, S3, KMS.

See docs/ for the architecture and compliance mapping.

## Terraform deployment order

Terraform resolves dependencies automatically inside `infra/`; do not try to apply its `.tf` files one at a time. Apply each directory in this order.

### 1. Bootstrap

Run this directory once first:

```powershell
cd .\bootstrap
terraform init
terraform plan
terraform apply
terraform output
```

Bootstrap files, in numbered order:

1. `01-providers.tf` - configures Terraform and AWS.
2. `02-variables.tf` - declares the bootstrap settings.
3. `03-state.tf` - creates the remote S3 state bucket.
4. `04-github_oidc.tf` - creates the GitHub Actions deployment role.
5. `05-outputs.tf` - prints the state bucket name and deploy role ARN.

After bootstrap, put the state bucket name in `infra/02-backend.tf` and save the deploy role ARN as the `AWS_ROLE_ARN` GitHub secret.

### 2. Build the Lambda bundles

Before planning or applying `infra/`, build the service bundles:

```powershell
cd ..\services
npm ci
npm run build
```

### 3. Main infrastructure

Apply the complete directory once:

```powershell
cd ..\infra
terraform init
terraform plan
terraform apply
```

Within `infra/`, the numbered filenames show the recommended reading/apply order:

1. `01-providers.tf` - configures Terraform providers.
2. `02-backend.tf` - configures remote state.
3. `03-variables.tf` - declares configuration values.
4. `04-locals.tf` - calculates shared names.
5. `05-kms.tf` - creates the encryption key.
6. `06-s3.tf` - creates the upload bucket.
7. `07-dynamodb.tf` - creates claims and policy tables.
8. `08-cognito.tf` - creates authentication resources.
9. `09-iam.tf` - creates Lambda execution roles and policies.
10. `10-lambda.tf` - creates Lambda functions.
11. `11-eventbridge.tf` - adds upload event routing.
12. `12-stepfunctions.tf` - creates the claims workflow.
13. `13-apigw.tf` - creates public API routes.
14. `14-outputs.tf` - prints API URLs and operational values.
