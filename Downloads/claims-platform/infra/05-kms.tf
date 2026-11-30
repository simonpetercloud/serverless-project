# =============================================================================
# infra/05-kms.tf: the encryption key for all customer data
#
# KMS (Key Management Service) holds the encryption key. S3 and DynamoDB use it
# to encrypt data at rest, and AWS only decrypts for callers allowed to use the key.
# "Customer-managed" means YOU own the key and control who can use it.
# =============================================================================

# Asks AWS "which account am I in?" Used here and in 04-locals.tf.
data "aws_caller_identity" "current" {}

# The key policy: the rulebook that says who can use or manage this key.
data "aws_iam_policy_document" "claims_key" {
  # This one statement gives the account's root principal full control. In AWS
  # that has a special effect: it lets normal IAM policies grant access to the
  # key. So each Lambda role gets its own narrow kms:* permissions in 09-iam.tf,
  # and the key policy itself doesn't have to list every role.
  statement {
    sid       = "EnableIAMPolicies"
    effect    = "Allow"
    actions   = ["kms:*"]
    resources = ["*"] # "*" in a key policy means "this key"

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }
}

# The key itself.
resource "aws_kms_key" "claims" {
  description             = "${var.project_name}-${var.environment} data encryption key"
  enable_key_rotation     = var.kms_enable_key_rotation  # AWS creates fresh key material every year
  deletion_window_in_days = var.kms_deletion_window_days # a deleted key waits this long before it's gone for good
  policy                  = data.aws_iam_policy_document.claims_key.json
}

# A friendly name for the key, e.g. "alias/claims-platform-dev".
resource "aws_kms_alias" "claims" {
  name          = "alias/${var.project_name}-${var.environment}"
  target_key_id = aws_kms_key.claims.key_id
}
