# =============================================================================
# identity/01-providers.tf
#
# WHAT THIS FOLDER IS FOR
# Run ONCE, by hand, in a brand-new AWS account. It creates the one thing the
# automated pipeline cannot create for itself: the IAM role GitHub Actions uses
# to log in to AWS.
#
# Why it can't be part of the pipeline: the pipeline needs this role BEFORE it
# can create anything, so the role has to exist first. That is also why it is
# never destroyed by the pipeline.
#
# If you already have a shared GitHub login role (for example
# "gitaction-terraform-oidc") you do NOT need to run this folder at all. Add this
# repository to that role with scripts/update-login-role-trust.sh instead. This
# folder is for accounts that have no such role yet.
#
# This folder keeps its state in a local file (terraform.tfstate). Keep that file.
# =============================================================================

terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project   = var.project_name
      ManagedBy = "terraform"
      Stack     = "identity"
    }
  }
}
