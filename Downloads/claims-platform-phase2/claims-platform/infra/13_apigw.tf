# =============================================================================
# infra/13_apigw.tf: the public HTTPS API
#
#   POST /claims        -> create-claim Lambda
#   GET  /claims/{id}   -> get-claim Lambda
#
# Both routes require a valid Cognito token. API Gateway checks the token
# BEFORE our code runs, so unauthenticated calls never reach the Lambdas.
# =============================================================================

# The API itself (a "REST API"). REGIONAL = served from this region.
resource "aws_api_gateway_rest_api" "claims" {
  name = "${local.name_prefix}-api"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

# The authorizer: "check the Authorization header against our Cognito user pool".
# It must be given the ID token, which carries the user's sub and groups.
resource "aws_api_gateway_authorizer" "cognito" {
  name            = "cognito"
  rest_api_id     = aws_api_gateway_rest_api.claims.id
  type            = "COGNITO_USER_POOLS"
  provider_arns   = [aws_cognito_user_pool.main.arn]
  identity_source = "method.request.header.Authorization"
}

# ---- URL paths. API Gateway builds them as a tree of "resources". ----
# /claims
resource "aws_api_gateway_resource" "claims" {
  rest_api_id = aws_api_gateway_rest_api.claims.id
  parent_id   = aws_api_gateway_rest_api.claims.root_resource_id # "/"
  path_part   = "claims"
}

# /claims/{id}   ({id} is a variable part of the URL)
resource "aws_api_gateway_resource" "claim_id" {
  rest_api_id = aws_api_gateway_rest_api.claims.id
  parent_id   = aws_api_gateway_resource.claims.id
  path_part   = "{id}"
}

# ======================= POST /claims =======================
# The "method" = the HTTP verb on a path, and who may call it.
resource "aws_api_gateway_method" "create_claim" {
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  resource_id   = aws_api_gateway_resource.claims.id
  http_method   = "POST"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

# The "integration" = what the method calls behind the scenes.
resource "aws_api_gateway_integration" "create_claim" {
  rest_api_id = aws_api_gateway_rest_api.claims.id
  resource_id = aws_api_gateway_resource.claims.id
  http_method = aws_api_gateway_method.create_claim.http_method

  # AWS_PROXY: pass the whole HTTP request to the Lambda and return whatever
  # response it produces. (Lambdas are always invoked with POST internally.)
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.create_claim.invoke_arn
}

# Permission for API Gateway to call the Lambda. Without it, calls fail with 500.
resource "aws_lambda_permission" "create_claim" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.create_claim.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.claims.execution_arn}/*/*" # any stage, any method of THIS API
}

# ======================= GET /claims/{id} =======================
resource "aws_api_gateway_method" "get_claim" {
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  resource_id   = aws_api_gateway_resource.claim_id.id
  http_method   = "GET"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id

  # Declares that {id} is part of the path, so event.pathParameters.id is filled in.
  request_parameters = {
    "method.request.path.id" = true
  }
}

resource "aws_api_gateway_integration" "get_claim" {
  rest_api_id             = aws_api_gateway_rest_api.claims.id
  resource_id             = aws_api_gateway_resource.claim_id.id
  http_method             = aws_api_gateway_method.get_claim.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.get_claim.invoke_arn
}

resource "aws_lambda_permission" "get_claim" {
  statement_id  = "AllowAPIGatewayInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.get_claim.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.claims.execution_arn}/*/*"
}

# ======================= Going live =======================
# A "deployment" is a snapshot of the API's configuration. API Gateway only
# serves a deployment, so changes don't take effect until a new one is made.
resource "aws_api_gateway_deployment" "claims" {
  rest_api_id = aws_api_gateway_rest_api.claims.id

  # Terraform wouldn't notice that these pieces changed, so we hash them: if any
  # one changes, the hash changes and a fresh deployment is created.
  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_resource.claims.id,
      aws_api_gateway_resource.claim_id.id,
      aws_api_gateway_method.create_claim.id,
      aws_api_gateway_method.get_claim.id,
      aws_api_gateway_integration.create_claim.id,
      aws_api_gateway_integration.get_claim.id,
      aws_api_gateway_authorizer.cognito.id,
    ]))
  }

  # Build the new deployment before removing the old one, so there is no gap.
  lifecycle {
    create_before_destroy = true
  }
}

# The "stage" is the live, named version of the API. It forms the URL suffix,
# e.g. https://<id>.execute-api.us-east-2.amazonaws.com/dev
resource "aws_api_gateway_stage" "main" {
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  deployment_id = aws_api_gateway_deployment.claims.id
  stage_name    = var.api_stage_name
}

# Rate limiting for every route ("*/*" = all paths, all methods). It protects
# your bill and your Lambdas from floods of requests.
resource "aws_api_gateway_method_settings" "all" {
  rest_api_id = aws_api_gateway_rest_api.claims.id
  stage_name  = aws_api_gateway_stage.main.stage_name
  method_path = "*/*"

  settings {
    throttling_burst_limit = var.api_throttle_burst_limit # short spikes allowed
    throttling_rate_limit  = var.api_throttle_rate_limit  # sustained requests per second
  }
}
