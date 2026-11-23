# Terraform packages the bundles produced by npm run build for Lambda deployment.
data "archive_file" "create_claim" {
  type        = "zip"
  source_dir  = "${path.module}/../services/dist/create-claim"
  output_path = "${path.module}/create-claim.zip"
}

# Keep the status function in its own archive so deployments remain independent.
data "archive_file" "get_claim" {
  type        = "zip"
  source_dir  = "${path.module}/../services/dist/get-claim"
  output_path = "${path.module}/get-claim.zip"
}

# Configure the create handler with storage names, KMS key, allowed origin, and URL lifetime.
resource "aws_lambda_function" "create_claim" {
  function_name    = local.create_function
  description      = "Create a claim and return a short-lived presigned upload URL."
  role             = aws_iam_role.create_claim.arn
  runtime          = var.lambda_runtime
  handler          = "index.handler"
  filename         = data.archive_file.create_claim.output_path
  source_code_hash = data.archive_file.create_claim.output_base64sha256
  architectures    = [var.lambda_architecture]
  memory_size      = var.lambda_memory_size
  timeout          = var.lambda_timeout_seconds

  environment {
    variables = {
      DYNAMO_TABLE_NAME      = aws_dynamodb_table.claims.name
      UPLOAD_BUCKET_NAME     = aws_s3_bucket.uploads.bucket
      UPLOAD_KMS_KEY_ARN     = aws_kms_key.claims.arn
      UPLOAD_URL_TTL_SECONDS = tostring(var.upload_url_ttl_seconds)
      ALLOWED_ORIGIN         = var.frontend_origin
      CUSTOMER_GROUP_NAME    = var.customer_group_name
      ADJUSTER_GROUP_NAME    = var.adjuster_group_name
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.create_claim,
    aws_iam_role_policy.create_claim_access,
  ]
}

# Configure the read handler with table name and the role names it checks in Cognito claims.
resource "aws_lambda_function" "get_claim" {
  function_name    = local.get_function
  description      = "Read claim status after checking the caller's ownership or adjuster role."
  role             = aws_iam_role.get_claim.arn
  runtime          = var.lambda_runtime
  handler          = "index.handler"
  filename         = data.archive_file.get_claim.output_path
  source_code_hash = data.archive_file.get_claim.output_base64sha256
  architectures    = [var.lambda_architecture]
  memory_size      = var.lambda_memory_size
  timeout          = var.lambda_timeout_seconds

  environment {
    variables = {
      DYNAMO_TABLE_NAME   = aws_dynamodb_table.claims.name
      ALLOWED_ORIGIN      = var.frontend_origin
      CUSTOMER_GROUP_NAME = var.customer_group_name
      ADJUSTER_GROUP_NAME = var.adjuster_group_name
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.get_claim,
    aws_iam_role_policy.get_claim_access,
  ]
}
