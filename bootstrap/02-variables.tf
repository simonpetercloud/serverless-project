# =============================================================================
# bootstrap/02-variables.tf
#
# Every constant for this folder lives here. To change a value, edit its
# "default" below (or override it with a terraform.tfvars file).
# =============================================================================

variable "aws_region" {
  description = "Region for the state bucket and all resources"
  type        = string
  default     = "us-east-2"
}

variable "project_name" {
  description = "Prefix used in resource names"
  type        = string
  default     = "claims-platform"
}

# --- GitHub details. They decide WHO is allowed to deploy to your AWS account.
variable "github_org" {
  description = "GitHub user or organisation that owns the repo"
  type        = string
  default     = "simonpetercloud"
}

variable "github_repo" {
  description = "Repository name allowed to assume the deploy role"
  type        = string
  default     = "serverless-project"
}

variable "github_environment" {
  description = "GitHub Actions environment used by the apply job"
  type        = string
  default     = "dev"
}

variable "deploy_role_policy_arn" {
  description = "Policy attached to the deploy role. Admin is fine to start; tighten once the infra stabilises."
  type        = string
  default     = "arn:aws:iam::aws:policy/AdministratorAccess"
}

variable "state_noncurrent_version_days" {
  description = "Days to keep old state file versions"
  type        = number
  default     = 90
}
