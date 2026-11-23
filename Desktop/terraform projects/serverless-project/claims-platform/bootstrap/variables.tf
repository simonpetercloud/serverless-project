# Region and name components are kept as inputs so bucket and IAM names are predictable.
variable "aws_region" {
  description = "AWS Region that contains the Terraform state bucket and deployment resources."
  type        = string
  default     = "us-east-2"
}

variable "project_name" {
  description = "Lowercase project slug used in resource names."
  type        = string
  default     = "claims-platform"

  validation {
    condition     = can(regex("^[a-z0-9-]{3,16}$", var.project_name))
    error_message = "project_name must be 3 to 16 lowercase letters, digits, or hyphens."
  }
}

variable "environment" {
  description = "Environment name used in resource names."
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z0-9-]{2,6}$", var.environment))
    error_message = "environment must be 2 to 6 lowercase letters, digits, or hyphens."
  }
}

# These repository settings are embedded in the OIDC trust policy.
variable "github_repository" {
  description = "GitHub repository in owner/name form. The role trusts only its configured branch and environment."
  type        = string

  validation {
    condition     = can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository must use owner/name form."
  }
}

variable "github_branch" {
  description = "Only this branch may obtain the GitHub deployment role outside the configured GitHub environment."
  type        = string
  default     = "main"
}

variable "github_environment_name" {
  description = "GitHub Actions environment allowed to assume the deployment role for apply."
  type        = string
  default     = "dev"
}

# Bound how long a workflow can keep its temporary AWS session.
variable "github_role_session_seconds" {
  description = "Maximum GitHub Actions role session duration in seconds."
  type        = number
  default     = 3600

  validation {
    condition     = var.github_role_session_seconds >= 3600 && var.github_role_session_seconds <= 43200
    error_message = "github_role_session_seconds must be between 3600 and 43200."
  }
}
