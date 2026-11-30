# =============================================================================
# infra/11-stepfunctions.tf: the claims workflow (a Step Functions "state machine")
#
# Step Functions runs a series of steps ("states") and handles retries, errors
# and branching for us. The steps themselves are defined in
# templates/claims-workflow.asl.json.tftpl. In plain words the flow is:
#
#   1. Work out the claim ID from the file's path in S3
#   2. Mark the claim "processing" (only the first event gets through, so a
#      duplicate S3 event does nothing)
#   3. Check the file's size and type
#   4. Extract text with the configured provider (the extract-text Lambda)
#   5. Apply the business rules (the validate-claim Lambda)
#   6. Branch: approve, send to manual review, or reject, and save the result
#   Any unexpected error marks the claim "failed".
# =============================================================================

# Where the workflow writes its execution logs.
resource "aws_cloudwatch_log_group" "workflow" {
  # The "vendedlogs" prefix avoids a CloudWatch size limit on log permissions.
  name              = "/aws/vendedlogs/states/${local.workflow_name}"
  retention_in_days = var.log_retention_days
}

# Trust policy: "the Step Functions service may use this role".
data "aws_iam_policy_document" "sfn_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["states.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "workflow" {
  name               = "${local.workflow_name}-role"
  assume_role_policy = data.aws_iam_policy_document.sfn_assume.json
}

# What the workflow itself is allowed to do.
data "aws_iam_policy_document" "workflow" {
  # Call our two Lambdas.
  statement {
    sid     = "InvokeWorkflowLambdas"
    actions = ["lambda:InvokeFunction"]
    resources = [
      aws_lambda_function.extract_text.arn,
      aws_lambda_function.validate_claim.arn,
    ]
  }

  # Update a claim's status. The workflow writes to DynamoDB directly (no Lambda).
  statement {
    sid       = "UpdateClaimStatus"
    actions   = ["dynamodb:UpdateItem"]
    resources = [aws_dynamodb_table.claims.arn]
  }

  # The claims table is encrypted with our key.
  statement {
    sid       = "UseKeyForClaimsTable"
    actions   = ["kms:GenerateDataKey", "kms:Decrypt", "kms:DescribeKey"]
    resources = [aws_kms_key.claims.arn]
  }

  # The workflow checks a file's size and type with HeadObject. AWS authorises
  # HeadObject with the s3:GetObject permission.
  statement {
    sid       = "InspectUploads"
    actions   = ["s3:GetObject"]
    resources = ["${aws_s3_bucket.uploads.arn}/uploads/*"]
  }

  # Needed to deliver execution logs. These log-delivery APIs can't be limited
  # to one resource, so "*" is required.
  statement {
    sid = "DeliverExecutionLogs"
    actions = [
      "logs:CreateLogDelivery",
      "logs:GetLogDelivery",
      "logs:UpdateLogDelivery",
      "logs:DeleteLogDelivery",
      "logs:ListLogDeliveries",
      "logs:PutResourcePolicy",
      "logs:DescribeResourcePolicies",
      "logs:DescribeLogGroups",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "workflow" {
  name   = "workflow"
  role   = aws_iam_role.workflow.id
  policy = data.aws_iam_policy_document.workflow.json
}

# The state machine itself.
resource "aws_sfn_state_machine" "claims" {
  name     = local.workflow_name
  role_arn = aws_iam_role.workflow.arn
  type     = "STANDARD" # long-running, with a full history of each step

  # templatefile() loads the JSON workflow definition and fills in the ${...}
  # placeholders with the values below (table name, Lambda ARNs, size limit).
  definition = templatefile("${path.module}/templates/claims-workflow.asl.json.tftpl", {
    claims_table        = aws_dynamodb_table.claims.name
    extract_lambda_arn  = aws_lambda_function.extract_text.arn
    validate_lambda_arn = aws_lambda_function.validate_claim.arn
    max_file_size_bytes = var.max_file_size_bytes
  })

  logging_configuration {
    log_destination        = "${aws_cloudwatch_log_group.workflow.arn}:*"
    include_execution_data = false # keeps claim data (personal information) out of logs
    level                  = "ERROR" # log only failures
  }

  # Make sure the permissions exist before the state machine is created.
  depends_on = [aws_iam_role_policy.workflow]
}
