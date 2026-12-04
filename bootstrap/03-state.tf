# =============================================================================
# bootstrap/03-state.tf: the S3 bucket that stores Terraform's state
#
# "State" is Terraform's notebook: a file listing everything it has built, so it
# knows what to change or delete next time. Keeping it in S3 (instead of on your
# laptop) means GitHub Actions and your laptop share the same notebook.
# =============================================================================

# Asks AWS "which account am I running in?" so we can put the account ID in the
# bucket name. S3 bucket names must be unique across ALL of AWS.
data "aws_caller_identity" "current" {}

locals {
  # The run ID is part of the name. Every pipeline run gets its own bucket, so a
  # leftover from a crashed run can never clash with the next run's bucket.
  # (scripts/ci-cleanup-leftovers.sh relies on this naming pattern.)
  state_bucket_name = "${var.project_name}-tfstate-${data.aws_caller_identity.current.account_id}-${var.run_id}"
}

resource "aws_s3_bucket" "state" {
  bucket = local.state_bucket_name

  # This bucket is disposable: the pipeline destroys it at the end of every run.
  # force_destroy lets Terraform empty it first (state file and old versions
  # included), otherwise the delete would fail with "bucket not empty".
  force_destroy = true
}

# Versioning keeps every older copy of the state file, so a bad change can be
# rolled back. Worth having on the state bucket even for a demo.
resource "aws_s3_bucket_versioning" "state" {
  bucket = aws_s3_bucket.state.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Encrypt the state at rest (it can contain sensitive values).
resource "aws_s3_bucket_server_side_encryption_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256" # AWS-managed keys; no extra cost
    }
  }
}

# Block every form of public access to the bucket.
resource "aws_s3_bucket_public_access_block" "state" {
  bucket                  = aws_s3_bucket.state.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Delete old state versions after a while so the bucket doesn't grow forever.
resource "aws_s3_bucket_lifecycle_configuration" "state" {
  bucket = aws_s3_bucket.state.id

  rule {
    id     = "expire-old-state-versions"
    status = "Enabled"

    filter {} # empty filter = applies to every object

    noncurrent_version_expiration {
      noncurrent_days = var.state_noncurrent_version_days
    }
  }
}

# A bucket policy is a rulebook attached to the bucket.
# This one says: "refuse any request that is not made over HTTPS (TLS)".
data "aws_iam_policy_document" "state_tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.state.arn,
      "${aws_s3_bucket.state.arn}/*", # the objects inside the bucket
    ]

    # "*" = everyone
    principals {
      type        = "*"
      identifiers = ["*"]
    }

    # Applies only when the request did NOT use secure transport.
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "state" {
  bucket = aws_s3_bucket.state.id
  policy = data.aws_iam_policy_document.state_tls_only.json

  # Apply the public-access block first so the two settings don't collide.
  depends_on = [aws_s3_bucket_public_access_block.state]
}
