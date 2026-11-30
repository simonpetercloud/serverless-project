# =============================================================================
# infra/12_eventbridge.tf: start the workflow when a document is uploaded
#
#   customer uploads file -> S3 -> EventBridge rule -> Step Functions workflow
#
# EventBridge is a message router. S3 announces "an object was created", and a
# rule matches those announcements and starts the state machine.
# =============================================================================

# Tell S3 to send its events to EventBridge (off by default).
# Note: this resource owns the bucket's whole notification setting.
resource "aws_s3_bucket_notification" "uploads" {
  bucket      = aws_s3_bucket.uploads.id
  eventbridge = true
}

# The rule: match "Object Created" events from OUR bucket, for keys under uploads/.
resource "aws_cloudwatch_event_rule" "claim_uploaded" {
  name        = "${local.name_prefix}-claim-uploaded"
  description = "Start the claims workflow when a document lands under uploads/"

  event_pattern = jsonencode({
    source        = ["aws.s3"]
    "detail-type" = ["Object Created"]
    detail = {
      bucket = { name = [aws_s3_bucket.uploads.id] }
      object = { key = [{ prefix = "uploads/" }] }
    }
  })
}

# EventBridge needs its own role so it is allowed to start the state machine.
data "aws_iam_policy_document" "events_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "events_start_workflow" {
  name               = "${local.name_prefix}-events-start-workflow"
  assume_role_policy = data.aws_iam_policy_document.events_assume.json
}

# The role may do one thing: start THIS state machine.
data "aws_iam_policy_document" "events_start_workflow" {
  statement {
    sid       = "StartClaimsWorkflow"
    actions   = ["states:StartExecution"]
    resources = [aws_sfn_state_machine.claims.arn]
  }
}

resource "aws_iam_role_policy" "events_start_workflow" {
  name   = "start-workflow"
  role   = aws_iam_role.events_start_workflow.id
  policy = data.aws_iam_policy_document.events_start_workflow.json
}

# The "target": when the rule matches, start the state machine. The S3 event is
# passed in as the workflow's input.
resource "aws_cloudwatch_event_target" "claims_workflow" {
  rule     = aws_cloudwatch_event_rule.claim_uploaded.name
  arn      = aws_sfn_state_machine.claims.arn
  role_arn = aws_iam_role.events_start_workflow.arn
}
