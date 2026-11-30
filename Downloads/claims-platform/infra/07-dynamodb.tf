# =============================================================================
# infra/07-dynamodb.tf: the two database tables
#
# DynamoDB is a key-value database. You look up a record by its key; there are
# no joins. Both tables are encrypted with our KMS key.
# =============================================================================

# --- Claims table: one record per submitted claim ----------------------------
resource "aws_dynamodb_table" "claims" {
  name = local.claims_table_name

  # PAY_PER_REQUEST = no capacity to manage; you pay only for what you use.
  # For a demo that is pennies.
  billing_mode = "PAY_PER_REQUEST"

  # The primary key. Each claim is found by its claimId.
  hash_key = "claimId"

  # Only attributes used as keys must be declared. Everything else (status,
  # amount, ...) is stored freely and doesn't need to be listed here.
  attribute {
    name = "claimId"
    type = "S" # S = string
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  # A "global secondary index" (GSI) is a second way to look things up: here,
  # "give me all claims for this customer". validate-claim uses it to find
  # duplicate claims.
  global_secondary_index {
    name            = var.claims_customer_index_name
    projection_type = "ALL" # copy every attribute into the index

    key_schema {
      attribute_name = "customerId"
      key_type       = "HASH"
    }
  }

  # Encrypt the table with our own KMS key.
  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.claims.arn
  }

  # Point-in-time recovery: lets you restore the table to any second in the last
  # 35 days. Costs pennies at demo size.
  point_in_time_recovery {
    enabled = true
  }
}

# --- Policies table: the insurance policies a claim is checked against -------
resource "aws_dynamodb_table" "policies" {
  name         = local.policies_table_name
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "policyNumber" # look a policy up by its number

  attribute {
    name = "policyNumber"
    type = "S"
  }

  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.claims.arn
  }

  point_in_time_recovery {
    enabled = true
  }
}

# Load the synthetic test policies (defined in 03-variables.tf) into the table.
# One table item is created per entry. Synthetic data only; never real policies.
resource "aws_dynamodb_table_item" "seed_policies" {
  for_each   = var.seed_policies # loop: one item per policy
  table_name = aws_dynamodb_table.policies.name
  hash_key   = aws_dynamodb_table.policies.hash_key

  # DynamoDB's raw format labels each value with its type: { S = "text" }.
  item = jsonencode({
    policyNumber = { S = each.key }
    startDate    = { S = each.value.startDate }
    endDate      = { S = each.value.endDate }
  })
}
