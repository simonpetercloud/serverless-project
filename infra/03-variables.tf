# =============================================================================
# infra/03-variables.tf: every constant for the project lives here
#
# Other files never hard-code values; they refer to these as var.<name>.
# To change something, edit its "default" below, or override it in a
# terraform.tfvars file.
# =============================================================================

# --- General ----------------------------------------------------------------
variable "aws_region" {
  description = "Region for all resources"
  type        = string
  default     = "us-east-2"
}

variable "project_name" {
  description = "Prefix used in resource names"
  type        = string
  default     = "claims-platform"
}

variable "run_id" {
  description = "Optional suffix for globally unique names (the uploads bucket). The pipeline passes the GitHub run ID; leave empty for a manual deploy."
  type        = string
  default     = ""
}

variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"
}

# --- KMS (encryption key) ----------------------------------------------------
variable "kms_deletion_window_days" {
  description = "Waiting period before a deleted key is destroyed (7-30)"
  type        = number
  default     = 7
}

variable "kms_enable_key_rotation" {
  description = "Rotate the customer-managed key automatically every year"
  type        = bool
  default     = true
}

# --- S3 uploads --------------------------------------------------------------
variable "cors_allowed_origins" {
  description = "Origins allowed to PUT to the presigned URL (tighten to your front-end URL in Phase 5)"
  type        = list(string)
  default     = ["*"]
}

variable "presigned_url_expiry_seconds" {
  description = "How long the presigned upload URL stays valid"
  type        = number
  default     = 300
}

# --- DynamoDB ----------------------------------------------------------------
variable "claims_table_name" {
  description = "Base name of the claims table"
  type        = string
  default     = "claims"
}

variable "claims_customer_index_name" {
  description = "GSI used to list a customer's claims"
  type        = string
  default     = "customer-index"
}

# --- Cognito (sign-in) -------------------------------------------------------
variable "cognito_groups" {
  description = "Groups created in the user pool"
  type        = list(string)
  default     = ["customer", "adjuster"]
}

variable "cognito_password_min_length" {
  type    = number
  default = 12
}

variable "cognito_token_validity_minutes" {
  description = "Lifetime of ID and access tokens"
  type        = number
  default     = 60
}

variable "cognito_refresh_token_validity_days" {
  type    = number
  default = 7
}

# --- Lambda ------------------------------------------------------------------
variable "lambda_runtime" {
  description = "Node 22 or newer: the PDF text reader needs the Iterator global, which Node 20 lacks"
  type        = string
  default     = "nodejs22.x"
}

variable "lambda_memory_mb" {
  type    = number
  default = 256
}

variable "lambda_timeout_seconds" {
  type    = number
  default = 10
}

variable "log_retention_days" {
  type    = number
  default = 14
}

variable "services_dist_dir" {
  description = "Where esbuild writes the bundled handlers (relative to infra/)"
  type        = string
  default     = "../services/dist"
}

# --- API Gateway -------------------------------------------------------------
variable "api_stage_name" {
  type    = string
  default = "dev"
}

variable "api_throttle_burst_limit" {
  type    = number
  default = 20
}

variable "api_throttle_rate_limit" {
  type    = number
  default = 10
}

# --- Phase 2: workflow -------------------------------------------------------
variable "text_extraction_mode" {
  description = "Text extraction provider: local PDF text extraction or AWS Textract OCR"
  type        = string
  default     = "pdf"

  validation {
    condition     = contains(["pdf", "textract"], var.text_extraction_mode)
    error_message = "text_extraction_mode must be either pdf or textract."
  }
}

variable "policies_table_name" {
  description = "Base name of the policies table"
  type        = string
  default     = "policies"
}

variable "seed_policies" {
  description = "Synthetic policies loaded into the policies table for testing"
  type = map(object({
    startDate = string
    endDate   = string
  }))
  default = {
    "POL-1001" = { startDate = "2026-01-01", endDate = "2026-12-31" } # active
    "POL-2002" = { startDate = "2025-01-01", endDate = "2025-12-31" } # expired
  }
}

variable "auto_approve_limit" {
  description = "Claims above this amount (NGN) go to manual review"
  type        = number
  default     = 1000000
}

variable "max_file_size_bytes" {
  description = "Largest document upload the workflow will process"
  type        = number
  default     = 10485760
}

variable "lambda_extract_timeout_seconds" {
  description = "Timeout for document text extraction"
  type        = number
  default     = 30
}
