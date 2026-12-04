# =============================================================================
# identity/02-variables.tf
# =============================================================================

variable "aws_region" {
  description = "Region for the provider (IAM itself is global)"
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

variable "github_branches" {
  description = "Branches whose pipeline runs may log in to AWS"
  type        = list(string)
  default     = ["main", "master"]
}

variable "deploy_role_policy_arn" {
  description = "Policy attached to the deploy role. Admin is fine for a demo; narrow it for anything real."
  type        = string
  default     = "arn:aws:iam::aws:policy/AdministratorAccess"
}
