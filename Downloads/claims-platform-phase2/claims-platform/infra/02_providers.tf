# =============================================================================
# infra/02_providers.tf: which tools Terraform needs and how it connects to AWS
# =============================================================================

terraform {
  # 1.10+ is needed because 01_backend.tf locks state with a file in S3.
  required_version = ">= 1.10.0"

  # "Providers" are plugins that let Terraform manage a kind of resource.
  required_providers {
    # Creates and manages AWS resources. "~> 6.0" = any 6.x, but not 7.0.
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    # Zips the Lambda code before upload (see 10_lambda.tf).
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}

provider "aws" {
  region = var.aws_region

  # Tags added automatically to every resource that supports tags.
  # They make it easy to find this project's resources and track their cost.
  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}
