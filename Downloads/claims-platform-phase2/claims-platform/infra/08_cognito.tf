# =============================================================================
# infra/08_cognito.tf: sign-in for customers and adjusters
#
# Cognito handles sign-up, passwords and login, and hands the user a signed
# token. API Gateway checks that token on every request (see 13_apigw.tf).
# =============================================================================

# The "user pool" is the list of people who can sign in.
resource "aws_cognito_user_pool" "main" {
  name = "${local.name_prefix}-users"

  username_attributes      = ["email"] # people sign in with their email address
  auto_verified_attributes = ["email"] # Cognito emails a code to confirm the address

  # Password rules
  password_policy {
    minimum_length    = var.cognito_password_min_length
    require_lowercase = true
    require_uppercase = true
    require_numbers   = true
    require_symbols   = true
  }

  # "Forgot password" works by emailing a verified address.
  account_recovery_setting {
    recovery_mechanism {
      name     = "verified_email"
      priority = 1
    }
  }
}

# The "app client" is what an app (or the CLI) uses to talk to the user pool.
# No client secret: a secret can't be kept hidden in a browser app, and this
# client will be used by the Phase 5 front end and for CLI testing.
resource "aws_cognito_user_pool_client" "web" {
  name            = "${local.name_prefix}-web"
  user_pool_id    = aws_cognito_user_pool.main.id
  generate_secret = false

  # Which login methods are allowed.
  explicit_auth_flows = [
    "ALLOW_USER_SRP_AUTH",      # secure password proof (what front ends use)
    "ALLOW_USER_PASSWORD_AUTH", # plain username+password (handy for CLI tests)
    "ALLOW_REFRESH_TOKEN_AUTH", # get new tokens without logging in again
  ]

  # Don't reveal whether an email is registered when a login fails.
  prevent_user_existence_errors = "ENABLED"

  # How long each token stays valid. The number is read in the units below.
  id_token_validity      = var.cognito_token_validity_minutes
  access_token_validity  = var.cognito_token_validity_minutes
  refresh_token_validity = var.cognito_refresh_token_validity_days

  token_validity_units {
    id_token      = "minutes"
    access_token  = "minutes"
    refresh_token = "days"
  }
}

# Groups: "customer" and "adjuster". A user's groups are written into their ID
# token (as "cognito:groups"), and the Lambdas use that to decide what they may
# do. for_each creates one group per name in var.cognito_groups.
resource "aws_cognito_user_group" "groups" {
  for_each     = toset(var.cognito_groups)
  name         = each.value
  user_pool_id = aws_cognito_user_pool.main.id
}
