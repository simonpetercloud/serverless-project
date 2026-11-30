# =============================================================================
# infra/14_outputs.tf: values printed after "terraform apply"
# You use these for testing. Run "terraform output" to see them again.
# =============================================================================

output "kms_key_arn" {
  description = "Customer-managed key used for S3, DynamoDB, SQS and SNS"
  value       = aws_kms_key.claims.arn
}

output "kms_key_alias" {
  value = aws_kms_alias.claims.name
}

output "api_url" {
  description = "Base URL; POST {api_url}/claims, GET {api_url}/claims/{id}"
  value       = aws_api_gateway_stage.main.invoke_url
}

output "user_pool_id" {
  value = aws_cognito_user_pool.main.id
}

output "user_pool_client_id" {
  value = aws_cognito_user_pool_client.web.id
}

output "uploads_bucket_name" {
  value = aws_s3_bucket.uploads.id
}

output "claims_table_name" {
  value = aws_dynamodb_table.claims.name
}

output "state_machine_arn" {
  value = aws_sfn_state_machine.claims.arn
}

output "policies_table_name" {
  value = aws_dynamodb_table.policies.name
}
