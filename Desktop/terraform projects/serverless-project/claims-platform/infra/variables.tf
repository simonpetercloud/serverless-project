# Project identity, naming, and browser origin.
variable "aws_region" {
  description = "AWS Region for all Phase 1 resources."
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

variable "frontend_origin" {
  description = "Single browser origin allowed by API and S3 CORS. Set this to the deployed UI origin before adding a front end."
  type        = string
  default     = "http://localhost:5173"

  validation {
    condition     = can(regex("^https?://[^/]+$", var.frontend_origin))
    error_message = "frontend_origin must be an origin such as https://claims.example.com, with no path."
  }
}

# Cognito account policy and group names.
variable "customer_group_name" {
  description = "Cognito group name assigned to claim owners."
  type        = string
  default     = "customer"
}

variable "adjuster_group_name" {
  description = "Cognito group name allowed to read any claim."
  type        = string
  default     = "adjuster"
}

variable "cognito_password_minimum_length" {
  description = "Minimum password length for the Cognito user pool."
  type        = number
  default     = 12

  validation {
    condition     = var.cognito_password_minimum_length >= 8 && var.cognito_password_minimum_length <= 99
    error_message = "cognito_password_minimum_length must be between 8 and 99."
  }
}

variable "cognito_deletion_protection" {
  description = "Cognito user pool deletion protection setting. Use ACTIVE for a protected production pool."
  type        = string
  default     = "INACTIVE"

  validation {
    condition     = contains(["ACTIVE", "INACTIVE"], var.cognito_deletion_protection)
    error_message = "cognito_deletion_protection must be ACTIVE or INACTIVE."
  }
}

# Encryption and presigned-upload settings.
variable "kms_deletion_window_days" {
  description = "Waiting period before a scheduled customer managed key deletion."
  type        = number
  default     = 30

  validation {
    condition     = var.kms_deletion_window_days >= 7 && var.kms_deletion_window_days <= 30
    error_message = "kms_deletion_window_days must be between 7 and 30."
  }
}

variable "upload_url_ttl_seconds" {
  description = "Lifetime of a presigned S3 upload URL in seconds."
  type        = number
  default     = 900

  validation {
    condition     = var.upload_url_ttl_seconds >= 60 && var.upload_url_ttl_seconds <= 3600
    error_message = "upload_url_ttl_seconds must be between 60 and 3600."
  }
}

# Lambda runtime and execution sizing.
variable "lambda_runtime" {
  description = "AWS Lambda managed Node.js runtime."
  type        = string
  default     = "nodejs24.x"
}

variable "lambda_architecture" {
  description = "Lambda instruction set architecture."
  type        = string
  default     = "arm64"

  validation {
    condition     = contains(["arm64", "x86_64"], var.lambda_architecture)
    error_message = "lambda_architecture must be arm64 or x86_64."
  }
}

variable "lambda_memory_size" {
  description = "Memory in MB allocated to each Lambda."
  type        = number
  default     = 256

  validation {
    condition     = var.lambda_memory_size >= 128 && var.lambda_memory_size <= 10240
    error_message = "lambda_memory_size must be between 128 and 10240 MB."
  }
}

variable "lambda_timeout_seconds" {
  description = "Maximum invocation duration in seconds for each API Lambda."
  type        = number
  default     = 10

  validation {
    condition     = var.lambda_timeout_seconds >= 1 && var.lambda_timeout_seconds <= 30
    error_message = "lambda_timeout_seconds must be between 1 and 30 seconds."
  }
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention in days for Lambda log groups."
  type        = number
  default     = 14

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.log_retention_days)
    error_message = "log_retention_days must be one of the CloudWatch Logs supported retention periods."
  }
}

# Data protection and retention controls.
variable "claims_table_point_in_time_recovery" {
  description = "Enable DynamoDB point in time recovery."
  type        = bool
  default     = true
}

variable "claims_table_deletion_protection" {
  description = "Prevent accidental deletion of the claims table."
  type        = bool
  default     = false
}

variable "uploads_bucket_force_destroy" {
  description = "Allow Terraform to remove all upload object versions when destroying the bucket. Keep false outside a disposable demo."
  type        = bool
  default     = false
}

# API Gateway stage and request-rate limits.
variable "api_stage_name" {
  description = "API Gateway stage name."
  type        = string
  default     = "dev"
}

variable "api_throttle_rate_limit" {
  description = "Steady state request limit per second for the API Gateway stage."
  type        = number
  default     = 10
}

variable "api_throttle_burst_limit" {
  description = "Maximum API Gateway burst request count."
  type        = number
  default     = 20
}
