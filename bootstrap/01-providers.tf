# =============================================================================
# bootstrap/01-providers.tf
#
# WHAT THIS FOLDER IS FOR
# It creates ONE thing: the S3 bucket where the main project (infra/) keeps its
# Terraform state. The pipeline runs this at the START of every run and destroys
# it again at the END, after the main stack has been destroyed.
#
# Its own state is a local file inside the CI runner, which exists only for the
# length of the run. That is fine, because the same run destroys everything it
# created. If a run crashes halfway, scripts/ci-cleanup-leftovers.sh finds the
# leftover bucket by name and removes it.
#
# (The GitHub login role used to live here. It moved to identity/, because the
# pipeline needs that role BEFORE it can create or destroy anything.)
# =============================================================================

terraform {
  # 1.10+ is required so the infra/ backend can lock state with a file in S3.
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0" # any 6.x release, but not 7.0
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "terraform"
      Stack     = "bootstrap"
    }
  }
}
