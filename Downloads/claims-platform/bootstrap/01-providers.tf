# =============================================================================
# bootstrap/01-providers.tf
#
# WHAT THIS FOLDER IS FOR
# Run once, by hand, before anything else. It creates two things that the main
# project (infra/) needs but cannot create for itself:
#   1. an S3 bucket where Terraform stores its "state" (03-state.tf)
#   2. an IAM role that GitHub Actions can use to deploy (04-github_oidc.tf)
#
# IMPORTANT: bootstrap keeps its OWN state in a local file (terraform.tfstate)
# in this folder, because the remote bucket doesn't exist yet. Don't delete
# that file, or Terraform will forget what it created here.
# =============================================================================

terraform {
  # 1.10+ is required so the infra/ backend can lock state with a file in S3.
  required_version = ">= 1.10.0"

  # A "provider" is a plugin that teaches Terraform about one kind of resource.
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # any 6.x release, but not 7.0
    }
  }
}

provider "aws" {
  region = var.aws_region

  # Tags added automatically to every resource that supports tags.
  # Handy for finding resources and tracking cost in the AWS console.
  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "terraform"
      Stack     = "bootstrap"
    }
  }
}
