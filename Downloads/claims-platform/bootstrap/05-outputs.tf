# =============================================================================
# bootstrap/05-outputs.tf: values printed after "terraform apply"
# You need both of these for the next steps.
# =============================================================================

output "state_bucket_name" {
  description = "Put this in infra/02-backend.tf"
  value       = aws_s3_bucket.state.id
}

output "github_deploy_role_arn" {
  description = "Save as the AWS_ROLE_ARN GitHub secret"
  value       = aws_iam_role.github_deploy.arn
}
