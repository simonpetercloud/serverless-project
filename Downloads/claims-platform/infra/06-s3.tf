# =============================================================================
# infra/06-s3.tf: the bucket where customers' claim documents are uploaded
#
# Customers upload straight to this bucket using a presigned URL (see the
# create-claim Lambda), so files never pass through our code.
# =============================================================================

resource "aws_s3_bucket" "uploads" {
  bucket        = local.uploads_bucket_name
  force_destroy = true # demo project: terraform destroy empties and deletes the bucket
}

# Encrypt every uploaded file with our KMS key (see 05-kms.tf).
resource "aws_s3_bucket_server_side_encryption_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    # A "bucket key" cuts down the number of calls to KMS, which lowers cost.
    bucket_key_enabled = true

    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.claims.arn
    }
  }
}

# Block every form of public access. Claim documents are private.
resource "aws_s3_bucket_public_access_block" "uploads" {
  bucket                  = aws_s3_bucket.uploads.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Housekeeping: clean up uploads that were started but never finished.
resource "aws_s3_bucket_lifecycle_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"

    filter {} # empty filter = applies to every object

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# CORS lets a web page on another domain upload to this bucket. A browser asks
# S3 "may this site PUT here?" before uploading. Needed for the Phase 5 front end.
resource "aws_s3_bucket_cors_configuration" "uploads" {
  bucket = aws_s3_bucket.uploads.id

  cors_rule {
    allowed_methods = ["PUT"]
    allowed_origins = var.cors_allowed_origins
    allowed_headers = ["*"]
    max_age_seconds = 3000 # browsers may cache the answer for 50 minutes
  }
}

# Bucket policy: refuse any request that is not made over HTTPS (TLS).
data "aws_iam_policy_document" "uploads_tls_only" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]

    resources = [
      aws_s3_bucket.uploads.arn,
      "${aws_s3_bucket.uploads.arn}/*", # the files inside
    ]

    principals {
      type        = "*"
      identifiers = ["*"] # everyone
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"] # only matches requests that did NOT use HTTPS
    }
  }
}

resource "aws_s3_bucket_policy" "uploads" {
  bucket = aws_s3_bucket.uploads.id
  policy = data.aws_iam_policy_document.uploads_tls_only.json

  depends_on = [aws_s3_bucket_public_access_block.uploads]
}
