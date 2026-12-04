# =============================================================================
# identity/04-outputs.tf
# =============================================================================

output "github_deploy_role_arn" {
  description = "Save as the AWS_ROLE_ARN secret in GitHub: Settings > Secrets and variables > Actions"
  value       = aws_iam_role.github_deploy.arn
}
