# Pin Terraform and providers so this stack behaves consistently in local and CI runs.
terraform {
  required_version = ">= 1.10.0, < 2.0.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.7"
    }
  }
}

# Configure the default AWS Region and common tags for supported resources.
provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "Terraform"
    }
  }
}

# Read the active account ID for globally unique bucket names and resource ARNs.
data "aws_caller_identity" "current" {}

# Derive resource names once so all Terraform files use the same project prefix.
locals {
  resource_prefix = "${var.project_name}-${var.environment}"
  table_name      = "${local.resource_prefix}-claims"
  bucket_name     = "${local.resource_prefix}-uploads-${data.aws_caller_identity.current.account_id}-${var.aws_region}"
  create_function = "${local.resource_prefix}-create-claim"
  get_function    = "${local.resource_prefix}-get-claim"
  api_name        = "${local.resource_prefix}-api"
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
    ManagedBy   = "Terraform"
  }
}
