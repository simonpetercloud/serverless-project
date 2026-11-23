# Create the identity store and baseline sign-in policy for claim users.
resource "aws_cognito_user_pool" "claims" {
  name                = "${local.resource_prefix}-users"
  deletion_protection = var.cognito_deletion_protection
  username_attributes = ["email"]

  auto_verified_attributes = ["email"]

  username_configuration {
    case_sensitive = false
  }

  password_policy {
    minimum_length                   = var.cognito_password_minimum_length
    require_lowercase                = true
    require_numbers                  = true
    require_symbols                  = true
    require_uppercase                = true
    temporary_password_validity_days = 7
  }

  admin_create_user_config {
    allow_admin_create_user_only = false
  }

  schema {
    attribute_data_type = "String"
    name                = "email"
    required            = true
    mutable             = true

    string_attribute_constraints {
      max_length = "320"
      min_length = "5"
    }
  }

  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }
}

# A public client has no embedded secret and can be used by CLI tools or a future browser UI.
resource "aws_cognito_user_pool_client" "claims_api" {
  name                                 = "${local.resource_prefix}-api-client"
  user_pool_id                         = aws_cognito_user_pool.claims.id
  generate_secret                      = false
  enable_token_revocation              = true
  prevent_user_existence_errors        = "ENABLED"
  refresh_token_validity               = 30
  access_token_validity                = 60
  id_token_validity                    = 60
  explicit_auth_flows                  = ["ALLOW_USER_SRP_AUTH", "ALLOW_USER_PASSWORD_AUTH", "ALLOW_REFRESH_TOKEN_AUTH"]
  supported_identity_providers         = ["COGNITO"]
  read_attributes                      = ["email", "email_verified"]
  write_attributes                     = ["email"]
  allowed_oauth_flows_user_pool_client = false

  token_validity_units {
    access_token  = "minutes"
    id_token      = "minutes"
    refresh_token = "days"
  }
}

# Customer membership is required by POST /claims and establishes claim ownership.
resource "aws_cognito_user_group" "customer" {
  name         = var.customer_group_name
  user_pool_id = aws_cognito_user_pool.claims.id
  description  = "Customers who may create claims and read their own claims."
  precedence   = 2
}

# Adjuster membership permits cross-customer reads in the get-claim handler.
resource "aws_cognito_user_group" "adjuster" {
  name         = var.adjuster_group_name
  user_pool_id = aws_cognito_user_pool.claims.id
  description  = "Adjusters who may read claims across customers."
  precedence   = 1
}
