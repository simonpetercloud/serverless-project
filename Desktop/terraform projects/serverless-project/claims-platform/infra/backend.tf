terraform {
  backend "s3" {
    # Supply bucket, key, and region with terraform init -backend-config.
    # Native S3 lock files require Terraform 1.10 or later.
    use_lockfile = true
  }
}
