# Store claim metadata with on-demand billing and a server-generated claim ID as the key.
resource "aws_dynamodb_table" "claims" {
  name                        = local.table_name
  billing_mode                = "PAY_PER_REQUEST"
  hash_key                    = "claimId"
  deletion_protection_enabled = var.claims_table_deletion_protection

  attribute {
    name = "claimId"
    type = "S"
  }

  attribute {
    name = "customerId"
    type = "S"
  }

  attribute {
    name = "createdAt"
    type = "S"
  }

  # Support a future endpoint that lists a customer's claims in creation order.
  global_secondary_index {
    name            = "customerId-createdAt-index"
    hash_key        = "customerId"
    range_key       = "createdAt"
    projection_type = "ALL"
  }

  # Use the same customer managed key as document uploads.
  server_side_encryption {
    enabled     = true
    kms_key_arn = aws_kms_key.claims.arn
  }

  # Retain recoverable table history for accidental edits or deletes.
  point_in_time_recovery {
    enabled = var.claims_table_point_in_time_recovery
  }

  tags = {
    Name = local.table_name
  }
}
