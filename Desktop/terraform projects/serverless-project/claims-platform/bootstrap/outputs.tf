# Values copied from these outputs configure the main backend and GitHub Actions secrets/variables.
output "state_bucket_name" {
  description = "Name of the versioned S3 bucket used for the Terraform backend."
  value       = aws_s3_bucket.terraform_state.bucket
}

output "state_region" {
  description = "AWS Region that contains the Terraform state bucket."
  value       = var.aws_region
}

output "state_key" {
  description = "Suggested state object key for the main infrastructure."
  value       = "${var.project_name}/${var.environment}/terraform.tfstate"
}

output "github_oidc_provider_arn" {
  description = "IAM OIDC provider trusted by the GitHub deployment role."
  value       = aws_iam_openid_connect_provider.github.arn
}

output "github_deployment_role_arn" {
  description = "Role ARN to store as the GitHub Actions AWS_ROLE_ARN secret."
  value       = aws_iam_role.github_deploy.arn
}
