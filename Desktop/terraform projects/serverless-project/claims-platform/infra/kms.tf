# The account root delegates administration; the two function roles receive key-use permissions.
data "aws_iam_policy_document" "claims_key" {
  statement {
    # Preserve an account-level recovery/admin path for this key.
    sid    = "AccountRootCanAdministerKey"
    effect = "Allow"

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }

    actions   = ["kms:*"]
    resources = ["*"]
  }

  statement {
    # Permit the claim Lambdas to encrypt/decrypt through DynamoDB and S3.
    sid    = "LambdaRolesCanUseKeyThroughClaimsServices"
    effect = "Allow"

    principals {
      type = "AWS"
      identifiers = [
        aws_iam_role.create_claim.arn,
        aws_iam_role.get_claim.arn,
      ]
    }

    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:GenerateDataKey*",
      "kms:ReEncrypt*",
    ]
    resources = ["*"]
  }

  statement {
    # Allow service-backed grants only when an AWS service creates them for an authorized request.
    sid    = "LambdaRolesCanCreateServiceGrants"
    effect = "Allow"

    principals {
      type = "AWS"
      identifiers = [
        aws_iam_role.create_claim.arn,
        aws_iam_role.get_claim.arn,
      ]
    }

    actions   = ["kms:CreateGrant"]
    resources = ["*"]

    condition {
      test     = "Bool"
      variable = "kms:GrantIsForAWSResource"
      values   = ["true"]
    }
  }
}

# Create a symmetric key with automatic rotation and a recoverable deletion delay.
resource "aws_kms_key" "claims" {
  description             = "Encryption key for ${var.project_name} ${var.environment} claims data"
  deletion_window_in_days = var.kms_deletion_window_days
  enable_key_rotation     = true
  policy                  = data.aws_iam_policy_document.claims_key.json

  tags = {
    Name = "${local.resource_prefix}-claims"
  }
}

# Give the key a stable human-readable alias separate from its generated ID.
resource "aws_kms_alias" "claims" {
  name          = "alias/${local.resource_prefix}/claims"
  target_key_id = aws_kms_key.claims.key_id
}
