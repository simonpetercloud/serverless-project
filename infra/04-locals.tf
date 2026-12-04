# =============================================================================
# infra/04-locals.tf: names built from variables
#
# A "local" is a named value computed once and reused. These build consistent
# resource names such as "claims-platform-dev-create-claim".
# =============================================================================

locals {
  # Prefix shared by almost every resource: "claims-platform-dev"
  name_prefix = "${var.project_name}-${var.environment}"

  # An optional per-run suffix, so a bucket deleted at the end of one pipeline run
  # can never clash with the bucket the next run creates. Empty for a manual deploy.
  run_suffix = var.run_id == "" ? "" : "-${var.run_id}"

  # S3 bucket names must be unique worldwide, so the account ID is added.
  # (data.aws_caller_identity is defined in 05-kms.tf.)
  uploads_bucket_name = "${local.name_prefix}-uploads-${data.aws_caller_identity.current.account_id}${local.run_suffix}"

  # DynamoDB table names
  claims_table_name   = "${local.name_prefix}-${var.claims_table_name}"
  policies_table_name = "${local.name_prefix}-${var.policies_table_name}"

  # Lambda function names. IAM roles and log groups are named after these.
  create_claim_function_name   = "${local.name_prefix}-create-claim"
  get_claim_function_name      = "${local.name_prefix}-get-claim"
  extract_text_function_name   = "${local.name_prefix}-extract-text"
  validate_claim_function_name = "${local.name_prefix}-validate-claim"

  # Step Functions state machine name
  workflow_name = "${local.name_prefix}-claims-workflow"
}
