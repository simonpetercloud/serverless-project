# =============================================================================
# infra/01-backend.tf: where Terraform keeps its state
#
# "State" is Terraform's notebook of everything it has built. It lives in the S3
# bucket that bootstrap/ creates.
#
# The bucket name is NOT written here. The pipeline creates a fresh bucket on
# every run, and a backend block cannot use variables, so the name is supplied
# when Terraform starts:
#
#   terraform -chdir=infra init -backend-config="bucket=<state bucket name>"
#
# (bootstrap prints the name: terraform -chdir=bootstrap output -raw state_bucket_name)
# =============================================================================
terraform {
  backend "s3" {
    key    = "infra/terraform.tfstate" # path of the state file inside the bucket
    region = "us-east-2"

    encrypt      = true # encrypt the state file at rest
    use_lockfile = true # lock via a file in S3 so two runs can't edit state at once
  }
}
