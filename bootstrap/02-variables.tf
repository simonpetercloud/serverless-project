# =============================================================================
# bootstrap/02-variables.tf
#
# Every constant for this folder lives here. To change a value, edit its
# "default" below (or override it with -var or TF_VAR_name).
# =============================================================================

variable "aws_region" {
  description = "Region for the state bucket"
  type        = string
  default     = "us-east-2"
}

variable "project_name" {
  description = "Prefix used in resource names"
  type        = string
  default     = "claims-platform"
}

variable "run_id" {
  description = "Makes the bucket name unique per run. The pipeline passes the GitHub run ID; by hand it stays \"local\"."
  type        = string
  default     = "local"
}

variable "state_noncurrent_version_days" {
  description = "Days to keep old state file versions"
  type        = number
  default     = 90
}
