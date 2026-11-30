# =============================================================================
# infra/02-backend.tf: where Terraform keeps its state
#
# "State" is Terraform's notebook of everything it has built. Storing it in the
# S3 bucket created by bootstrap/ means your laptop and GitHub Actions share it.
#
# Backend blocks cannot use variables, so these values are written out literally.
# The bucket name is the "state_bucket_name" output from bootstrap/.
# =============================================================================
terraform {
  backend "s3" {
    bucket = "claims-platform-tfstate-130661417283" # <- check this matches your bootstrap output
    key    = "infra/terraform.tfstate"              # path of the state file inside the bucket
    region = "us-east-2"

    encrypt      = true # encrypt the state file at rest
    use_lockfile = true # lock via a file in S3 so two runs can't edit state at once
  }
}
