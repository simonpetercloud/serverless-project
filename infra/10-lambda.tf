# =============================================================================
# infra/10-lambda.tf: the four Lambda functions
#
# A Lambda is a small piece of code AWS runs on demand. Our TypeScript is bundled
# by esbuild into services/dist/<name>/index.js. Terraform zips that file and
# uploads it. Run "npm run build" in services/ BEFORE terraform, or the zip
# step can't find the file.
#
#   create-claim    POST /claims         saves a claim, returns an upload URL
#   get-claim       GET /claims/{id}     returns a claim's status
#   extract-text    (workflow)           extracts embedded PDF text or uses Textract
#   validate-claim  (workflow)           applies the business rules
# =============================================================================

# ---------- create-claim ----------
# Zip the bundled code. output_base64sha256 changes when the code changes,
# which is how Terraform knows to redeploy the function.
data "archive_file" "create_claim" {
  type        = "zip"
  source_file = "${var.services_dist_dir}/create-claim/index.js"
  output_path = "${path.module}/build/create-claim.zip"
}

# We create the log group ourselves so we can set how long logs are kept.
# (Otherwise Lambda creates one that keeps logs forever, and costs add up.)
resource "aws_cloudwatch_log_group" "create_claim" {
  name              = "/aws/lambda/${local.create_claim_function_name}"
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "create_claim" {
  function_name = local.create_claim_function_name
  role          = aws_iam_role.create_claim.arn # the permissions from 09-iam.tf
  runtime       = var.lambda_runtime
  handler       = "index.handler" # file "index", exported function "handler"
  memory_size   = var.lambda_memory_mb
  timeout       = var.lambda_timeout_seconds
  filename      = data.archive_file.create_claim.output_path

  # Redeploy whenever the zip's contents change.
  source_code_hash = data.archive_file.create_claim.output_base64sha256

  # Settings the code reads at runtime with process.env.<NAME>.
  environment {
    variables = {
      TABLE_NAME           = aws_dynamodb_table.claims.name
      BUCKET_NAME          = aws_s3_bucket.uploads.id
      URL_EXPIRY_SECONDS   = tostring(var.presigned_url_expiry_seconds)
      TEXT_EXTRACTION_MODE = var.text_extraction_mode
    }
  }

  # Make sure the log group exists first, or Lambda would create its own.
  depends_on = [aws_cloudwatch_log_group.create_claim]
}

# ---------- get-claim ----------
data "archive_file" "get_claim" {
  type        = "zip"
  source_file = "${var.services_dist_dir}/get-claim/index.js"
  output_path = "${path.module}/build/get-claim.zip"
}

resource "aws_cloudwatch_log_group" "get_claim" {
  name              = "/aws/lambda/${local.get_claim_function_name}"
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "get_claim" {
  function_name    = local.get_claim_function_name
  role             = aws_iam_role.get_claim.arn
  runtime          = var.lambda_runtime
  handler          = "index.handler"
  memory_size      = var.lambda_memory_mb
  timeout          = var.lambda_timeout_seconds
  filename         = data.archive_file.get_claim.output_path
  source_code_hash = data.archive_file.get_claim.output_base64sha256

  environment {
    variables = {
      TABLE_NAME = aws_dynamodb_table.claims.name
    }
  }

  depends_on = [aws_cloudwatch_log_group.get_claim]
}

# ---------- extract-text (Phase 2) ----------
data "archive_file" "extract_text" {
  type        = "zip"
  source_dir  = "${var.services_dist_dir}/extract-text"
  output_path = "${path.module}/build/extract-text.zip"
}

resource "aws_cloudwatch_log_group" "extract_text" {
  name              = "/aws/lambda/${local.extract_text_function_name}"
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "extract_text" {
  function_name    = local.extract_text_function_name
  role             = aws_iam_role.extract_text.arn
  runtime          = var.lambda_runtime
  handler          = "index.handler"
  memory_size      = var.lambda_memory_mb
  timeout          = var.lambda_extract_timeout_seconds
  filename         = data.archive_file.extract_text.output_path
  source_code_hash = data.archive_file.extract_text.output_base64sha256

  # The bucket, key, and content type arrive in the workflow input.
  environment {
    variables = {
      TEXT_EXTRACTION_MODE = var.text_extraction_mode
    }
  }

  depends_on = [aws_cloudwatch_log_group.extract_text]
}

# ---------- validate-claim (Phase 2) ----------
data "archive_file" "validate_claim" {
  type        = "zip"
  source_file = "${var.services_dist_dir}/validate-claim/index.js"
  output_path = "${path.module}/build/validate-claim.zip"
}

resource "aws_cloudwatch_log_group" "validate_claim" {
  name              = "/aws/lambda/${local.validate_claim_function_name}"
  retention_in_days = var.log_retention_days
}

resource "aws_lambda_function" "validate_claim" {
  function_name    = local.validate_claim_function_name
  role             = aws_iam_role.validate_claim.arn
  runtime          = var.lambda_runtime
  handler          = "index.handler"
  memory_size      = var.lambda_memory_mb
  timeout          = var.lambda_timeout_seconds
  filename         = data.archive_file.validate_claim.output_path
  source_code_hash = data.archive_file.validate_claim.output_base64sha256

  environment {
    variables = {
      CLAIMS_TABLE       = aws_dynamodb_table.claims.name
      POLICIES_TABLE     = aws_dynamodb_table.policies.name
      CUSTOMER_INDEX     = var.claims_customer_index_name
      AUTO_APPROVE_LIMIT = tostring(var.auto_approve_limit) # environment values must be strings
    }
  }

  depends_on = [aws_cloudwatch_log_group.validate_claim]
}
