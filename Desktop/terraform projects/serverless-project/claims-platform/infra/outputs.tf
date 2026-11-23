# These outputs give operators the endpoints and identifiers needed for setup and manual tests.
output "api_base_url" {
  description = "Base URL for the deployed API Gateway stage."
  value       = aws_api_gateway_stage.claims.invoke_url
}

output "create_claim_endpoint" {
  description = "POST endpoint that creates a claim and returns an upload URL."
  value       = "${aws_api_gateway_stage.claims.invoke_url}/claims"
}

output "get_claim_endpoint_template" {
  description = "GET endpoint template for reading a claim by ID."
  value       = "${aws_api_gateway_stage.claims.invoke_url}/claims/{claimId}"
}

output "claims_table_name" {
  description = "DynamoDB table that stores claim metadata and status."
  value       = aws_dynamodb_table.claims.name
}

output "uploads_bucket_name" {
  description = "Private S3 bucket for claim documents."
  value       = aws_s3_bucket.uploads.bucket
}

output "kms_key_arn" {
  description = "Customer managed KMS key used for S3 uploads and DynamoDB."
  value       = aws_kms_key.claims.arn
}

output "cognito_user_pool_id" {
  description = "Cognito user pool ID used to authenticate API callers."
  value       = aws_cognito_user_pool.claims.id
}

output "cognito_user_pool_client_id" {
  description = "Public Cognito app client ID for obtaining user tokens."
  value       = aws_cognito_user_pool_client.claims_api.id
}
