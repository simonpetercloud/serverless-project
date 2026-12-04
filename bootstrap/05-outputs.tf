# =============================================================================
# bootstrap/05-outputs.tf: values printed after "terraform apply"
# =============================================================================

output "state_bucket_name" {
  description = "Passed to the infra backend with: terraform init -backend-config=\"bucket=<this value>\""
  value       = aws_s3_bucket.state.id
}
