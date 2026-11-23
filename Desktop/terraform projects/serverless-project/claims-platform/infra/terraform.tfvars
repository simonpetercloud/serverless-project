# Resource location and environment identity.
aws_region      = "us-east-2"
project_name    = "claims-platform"
environment     = "dev"
frontend_origin = "http://localhost:5173"
# Cognito access groups and user-pool defaults.
customer_group_name             = "customer"
adjuster_group_name             = "adjuster"
cognito_password_minimum_length = 12
cognito_deletion_protection     = "INACTIVE"
# Encryption key and temporary upload URL lifetime.
kms_deletion_window_days = 30
upload_url_ttl_seconds   = 900
# Lambda runtime and compute sizing.
lambda_runtime         = "nodejs24.x"
lambda_architecture    = "arm64"
lambda_memory_size     = 256
lambda_timeout_seconds = 10
# Data recovery and deletion safeguards.
log_retention_days                  = 14
claims_table_point_in_time_recovery = true
claims_table_deletion_protection    = false
uploads_bucket_force_destroy        = false
# API stage and throttling defaults.
api_stage_name           = "dev"
api_throttle_rate_limit  = 10
api_throttle_burst_limit = 20
