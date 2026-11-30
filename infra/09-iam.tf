# =============================================================================
# infra/09-iam.tf: permissions for each Lambda function
#
# PRINCIPLE: least privilege. Every function gets its own IAM "role" listing
# exactly the actions it needs on exactly the resources it uses. No wildcards,
# apart from the few AWS APIs that don't support naming a specific resource.
#
# Each role has two parts:
#   - a TRUST policy: which service may use the role (here, Lambda)
#   - a PERMISSIONS policy: what the role may do
# =============================================================================

# Shared trust policy: "the Lambda service may assume this role".
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

# -------------------- create-claim --------------------
resource "aws_iam_role" "create_claim" {
  name               = "${local.create_claim_function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "create_claim" {
  # Write its own log lines, and nothing else in CloudWatch.
  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.create_claim.arn}:*"]
  }

  # Save the new claim record.
  statement {
    sid       = "PutClaim"
    actions   = ["dynamodb:PutItem"]
    resources = [aws_dynamodb_table.claims.arn]
  }

  # A presigned URL carries the permissions of whoever signed it. So this role
  # must itself be allowed to put objects, but only under uploads/.
  statement {
    sid       = "PresignUploads"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/uploads/*"]
  }

  # The table and the bucket are encrypted with our key, so the role needs to
  # use that one key (and no other).
  statement {
    sid       = "UseKey"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt", "kms:DescribeKey"]
    resources = [aws_kms_key.claims.arn]
  }
}

resource "aws_iam_role_policy" "create_claim" {
  name   = "create-claim"
  role   = aws_iam_role.create_claim.id
  policy = data.aws_iam_policy_document.create_claim.json
}

# -------------------- get-claim --------------------
resource "aws_iam_role" "get_claim" {
  name               = "${local.get_claim_function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "get_claim" {
  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.get_claim.arn}:*"]
  }

  # Read-only: it can fetch one claim and cannot change anything.
  statement {
    sid       = "ReadClaim"
    actions   = ["dynamodb:GetItem"]
    resources = [aws_dynamodb_table.claims.arn]
  }

  # Decrypt only; it never needs to encrypt.
  statement {
    sid       = "UseKeyToDecrypt"
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = [aws_kms_key.claims.arn]
  }
}

resource "aws_iam_role_policy" "get_claim" {
  name   = "get-claim"
  role   = aws_iam_role.get_claim.id
  policy = data.aws_iam_policy_document.get_claim.json
}

# -------------------- extract-text (reads S3; optionally calls Textract) ----
resource "aws_iam_role" "extract_text" {
  name               = "${local.extract_text_function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "extract_text" {
  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.extract_text.arn}:*"]
  }

  # The local PDF parser reads uploaded documents using this role.
  statement {
    sid       = "ReadUploads"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/uploads/*"]
  }

  # The file is encrypted with our key, so reading it needs decrypt access.
  statement {
    sid       = "DecryptUploads"
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = [aws_kms_key.claims.arn]
  }

  # Enable the Textract permission only when that extraction mode is selected.
  dynamic "statement" {
    for_each = var.text_extraction_mode == "textract" ? [1] : []
    content {
      sid       = "ReadDocumentText"
      actions   = ["textract:DetectDocumentText"]
      resources = ["*"]
    }
  }
}

resource "aws_iam_role_policy" "extract_text" {
  name   = "extract-text"
  role   = aws_iam_role.extract_text.id
  policy = data.aws_iam_policy_document.extract_text.json
}

# -------------------- validate-claim --------------------
resource "aws_iam_role" "validate_claim" {
  name               = "${local.validate_claim_function_name}-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
}

data "aws_iam_policy_document" "validate_claim" {
  statement {
    sid       = "WriteLogs"
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.validate_claim.arn}:*"]
  }

  # Load the claim being validated.
  statement {
    sid       = "ReadClaim"
    actions   = ["dynamodb:GetItem"]
    resources = [aws_dynamodb_table.claims.arn]
  }

  # Search the customer-index for duplicate claims. Queries on an index need
  # permission on the index itself, not just the table.
  statement {
    sid       = "FindDuplicates"
    actions   = ["dynamodb:Query"]
    resources = ["${aws_dynamodb_table.claims.arn}/index/${var.claims_customer_index_name}"]
  }

  # Look up the policy the claim is made against.
  statement {
    sid       = "ReadPolicy"
    actions   = ["dynamodb:GetItem"]
    resources = [aws_dynamodb_table.policies.arn]
  }

  statement {
    sid       = "UseKeyToDecrypt"
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = [aws_kms_key.claims.arn]
  }
}

resource "aws_iam_role_policy" "validate_claim" {
  name   = "validate-claim"
  role   = aws_iam_role.validate_claim.id
  policy = data.aws_iam_policy_document.validate_claim.json
}
