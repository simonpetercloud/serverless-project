# Both execution roles are trusted only by the Lambda service.
data "aws_iam_policy_document" "lambda_assume_role" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# Keep create and read permissions in separate roles so each function has only its own access.
resource "aws_iam_role" "create_claim" {
  name               = "${local.create_function}-execution"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  description        = "Execution role for creating a claim and signing its upload URL."
}

# This role can read claim items but cannot write claims or upload documents.
resource "aws_iam_role" "get_claim" {
  name               = "${local.get_function}-execution"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
  description        = "Execution role for reading a claim after an ownership check."
}

# Pre-create log groups to set retention and avoid broad CreateLogGroup runtime permissions.
resource "aws_cloudwatch_log_group" "create_claim" {
  name              = "/aws/lambda/${local.create_function}"
  retention_in_days = var.log_retention_days
}

# Apply the same retention limit to the status-read function's logs.
resource "aws_cloudwatch_log_group" "get_claim" {
  name              = "/aws/lambda/${local.get_function}"
  retention_in_days = var.log_retention_days
}

# The create function may write one claim, sign uploads under uploads/, use KMS, and write its own logs.
data "aws_iam_policy_document" "create_claim_access" {
  statement {
    # Only create claim records; this role cannot read or update the table.
    sid       = "WriteClaims"
    effect    = "Allow"
    actions   = ["dynamodb:PutItem"]
    resources = [aws_dynamodb_table.claims.arn]
  }

  statement {
    # Presign PUTs only within the uploads namespace.
    sid       = "SignUploadForClaimsPrefix"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/uploads/*"]
  }

  statement {
    # Grant the KMS operations required by DynamoDB and SSE-KMS uploads.
    sid    = "UseClaimsKey"
    effect = "Allow"
    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:GenerateDataKey*",
      "kms:ReEncrypt*",
    ]
    resources = [aws_kms_key.claims.arn]
  }

  statement {
    # Restrict service grant creation to AWS-managed integrations.
    sid       = "CreateOnlyServiceGrants"
    effect    = "Allow"
    actions   = ["kms:CreateGrant"]
    resources = [aws_kms_key.claims.arn]

    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }

  statement {
    # Create log streams only in this function's log group.
    sid       = "WriteOnlyOwnLogStream"
    effect    = "Allow"
    actions   = ["logs:CreateLogStream"]
    resources = [aws_cloudwatch_log_group.create_claim.arn]
  }

  statement {
    # Append log events only to streams under this function's group.
    sid       = "WriteOwnLogEvents"
    effect    = "Allow"
    actions   = ["logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.create_claim.arn}:log-stream:*"]
  }
}

# The get function can read a single item and write only to its own log group.
data "aws_iam_policy_document" "get_claim_access" {
  statement {
    # GetItem supports the handler's claimId lookup without granting scans or queries.
    sid       = "ReadClaimsById"
    effect    = "Allow"
    actions   = ["dynamodb:GetItem"]
    resources = [aws_dynamodb_table.claims.arn]
  }

  statement {
    # Allow the KMS operations DynamoDB needs when reading CMK-encrypted items.
    sid    = "UseClaimsKeyForTableReads"
    effect = "Allow"
    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:GenerateDataKey*",
      "kms:ReEncrypt*",
    ]
    resources = [aws_kms_key.claims.arn]
  }

  statement {
    # Restrict service grant creation to AWS-managed integrations.
    sid       = "CreateOnlyServiceGrants"
    effect    = "Allow"
    actions   = ["kms:CreateGrant"]
    resources = [aws_kms_key.claims.arn]

    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }

  statement {
    # Create log streams only in this function's log group.
    sid       = "WriteOnlyOwnLogStream"
    effect    = "Allow"
    actions   = ["logs:CreateLogStream"]
    resources = [aws_cloudwatch_log_group.get_claim.arn]
  }

  statement {
    # Append log events only to streams under this function's group.
    sid       = "WriteOwnLogEvents"
    effect    = "Allow"
    actions   = ["logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.get_claim.arn}:log-stream:*"]
  }
}

# Attach the create permissions to only the create Lambda role.
resource "aws_iam_role_policy" "create_claim_access" {
  name   = "${local.create_function}-access"
  role   = aws_iam_role.create_claim.id
  policy = data.aws_iam_policy_document.create_claim_access.json
}

# Attach the read permissions to only the get Lambda role.
resource "aws_iam_role_policy" "get_claim_access" {
  name   = "${local.get_function}-access"
  role   = aws_iam_role.get_claim.id
  policy = data.aws_iam_policy_document.get_claim_access.json
}
