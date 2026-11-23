# Create the regional REST API that fronts both Lambda functions.
resource "aws_api_gateway_rest_api" "claims" {
  name        = local.api_name
  description = "Claims Platform Phase 1 API"

  endpoint_configuration {
    types = ["REGIONAL"]
  }
}

# Verify Cognito user-pool tokens before protected methods reach a Lambda.
resource "aws_api_gateway_authorizer" "cognito" {
  name            = "${local.resource_prefix}-cognito"
  rest_api_id     = aws_api_gateway_rest_api.claims.id
  type            = "COGNITO_USER_POOLS"
  provider_arns   = [aws_cognito_user_pool.claims.arn]
  identity_source = "method.request.header.Authorization"
  # Evaluate each token on every request so recently changed group membership is not cached.
  authorizer_result_ttl_in_seconds = 0
}

# Define /claims and its /{claimId} child path.
resource "aws_api_gateway_resource" "claims" {
  rest_api_id = aws_api_gateway_rest_api.claims.id
  parent_id   = aws_api_gateway_rest_api.claims.root_resource_id
  path_part   = "claims"
}

resource "aws_api_gateway_resource" "claim_id" {
  rest_api_id = aws_api_gateway_rest_api.claims.id
  parent_id   = aws_api_gateway_resource.claims.id
  path_part   = "{claimId}"
}

# POST /claims creates a record and returns a presigned upload URL.
resource "aws_api_gateway_method" "create_claim" {
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  resource_id   = aws_api_gateway_resource.claims.id
  http_method   = "POST"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

# Forward the full request and Cognito claims to the create Lambda.
resource "aws_api_gateway_integration" "create_claim" {
  rest_api_id             = aws_api_gateway_rest_api.claims.id
  resource_id             = aws_api_gateway_resource.claims.id
  http_method             = aws_api_gateway_method.create_claim.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.create_claim.invoke_arn
}

# GET /claims/{claimId} is also authenticated by the Cognito user pool.
resource "aws_api_gateway_method" "get_claim" {
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  resource_id   = aws_api_gateway_resource.claim_id.id
  http_method   = "GET"
  authorization = "COGNITO_USER_POOLS"
  authorizer_id = aws_api_gateway_authorizer.cognito.id
}

# Forward the path parameter and authorizer claims to the get Lambda.
resource "aws_api_gateway_integration" "get_claim" {
  rest_api_id             = aws_api_gateway_rest_api.claims.id
  resource_id             = aws_api_gateway_resource.claim_id.id
  http_method             = aws_api_gateway_method.get_claim.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.get_claim.invoke_arn
}

# Reuse one OPTIONS method/integration definition for both API resources.
locals {
  cors_resources = {
    claims = aws_api_gateway_resource.claims.id
    claim  = aws_api_gateway_resource.claim_id.id
  }
}

# Allow unauthenticated browser preflight requests; the actual methods still require Cognito.
resource "aws_api_gateway_method" "cors" {
  for_each      = local.cors_resources
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  resource_id   = each.value
  http_method   = "OPTIONS"
  authorization = "NONE"
}

# Return a static mock response for preflight without invoking a Lambda.
resource "aws_api_gateway_integration" "cors" {
  for_each    = aws_api_gateway_method.cors
  rest_api_id = aws_api_gateway_rest_api.claims.id
  resource_id = local.cors_resources[each.key]
  http_method = each.value.http_method
  type        = "MOCK"

  request_templates = {
    "application/json" = "{\"statusCode\": 200}"
  }
}

# Declare the headers that the mock OPTIONS response is allowed to return.
resource "aws_api_gateway_method_response" "cors" {
  for_each    = aws_api_gateway_method.cors
  rest_api_id = aws_api_gateway_rest_api.claims.id
  resource_id = local.cors_resources[each.key]
  http_method = each.value.http_method
  status_code = "200"

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = true
    "method.response.header.Access-Control-Allow-Methods" = true
    "method.response.header.Access-Control-Allow-Origin"  = true
  }
}

# Set the permitted origin and methods on both preflight responses.
resource "aws_api_gateway_integration_response" "cors" {
  for_each    = aws_api_gateway_method.cors
  rest_api_id = aws_api_gateway_rest_api.claims.id
  resource_id = local.cors_resources[each.key]
  http_method = each.value.http_method
  status_code = aws_api_gateway_method_response.cors[each.key].status_code

  response_parameters = {
    "method.response.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
    "method.response.header.Access-Control-Allow-Methods" = "'GET,OPTIONS,POST'"
    "method.response.header.Access-Control-Allow-Origin"  = "'${var.frontend_origin}'"
  }

  response_templates = {
    "application/json" = ""
  }
}

# Add CORS headers to API Gateway errors such as missing or invalid tokens.
resource "aws_api_gateway_gateway_response" "default_4xx" {
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  response_type = "DEFAULT_4XX"

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
    "gatewayresponse.header.Access-Control-Allow-Methods" = "'GET,OPTIONS,POST'"
    "gatewayresponse.header.Access-Control-Allow-Origin"  = "'${var.frontend_origin}'"
  }
}

# Add the same CORS headers to API Gateway server errors.
resource "aws_api_gateway_gateway_response" "default_5xx" {
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  response_type = "DEFAULT_5XX"

  response_parameters = {
    "gatewayresponse.header.Access-Control-Allow-Headers" = "'Content-Type,Authorization'"
    "gatewayresponse.header.Access-Control-Allow-Methods" = "'GET,OPTIONS,POST'"
    "gatewayresponse.header.Access-Control-Allow-Origin"  = "'${var.frontend_origin}'"
  }
}

# Redeploy whenever routes, integrations, authorization, or CORS configuration changes.
resource "aws_api_gateway_deployment" "claims" {
  rest_api_id = aws_api_gateway_rest_api.claims.id

  triggers = {
    redeployment = sha1(jsonencode([
      aws_api_gateway_method.create_claim.id,
      aws_api_gateway_integration.create_claim.uri,
      aws_api_gateway_method.get_claim.id,
      aws_api_gateway_integration.get_claim.uri,
      aws_api_gateway_authorizer.cognito.id,
      aws_api_gateway_method.cors,
      aws_api_gateway_integration_response.cors,
      aws_api_gateway_gateway_response.default_4xx,
      aws_api_gateway_gateway_response.default_5xx,
    ]))
  }

  lifecycle {
    create_before_destroy = true
  }

  depends_on = [
    aws_api_gateway_integration.create_claim,
    aws_api_gateway_integration.get_claim,
    aws_api_gateway_integration_response.cors,
    aws_api_gateway_gateway_response.default_4xx,
    aws_api_gateway_gateway_response.default_5xx,
  ]
}

# Publish the API deployment under the configurable stage name.
resource "aws_api_gateway_stage" "claims" {
  deployment_id = aws_api_gateway_deployment.claims.id
  rest_api_id   = aws_api_gateway_rest_api.claims.id
  stage_name    = var.api_stage_name

  tags = {
    Name = "${local.api_name}-${var.api_stage_name}"
  }
}

# Enable basic stage metrics and set default request/burst throttling.
resource "aws_api_gateway_method_settings" "all" {
  rest_api_id = aws_api_gateway_rest_api.claims.id
  stage_name  = aws_api_gateway_stage.claims.stage_name
  method_path = "*/*"

  settings {
    metrics_enabled        = true
    data_trace_enabled     = false
    throttling_rate_limit  = var.api_throttle_rate_limit
    throttling_burst_limit = var.api_throttle_burst_limit
  }
}

# Allow only this API's POST /claims route to invoke the create function.
resource "aws_lambda_permission" "create_claim_from_api" {
  statement_id  = "AllowApiGatewayInvokeCreateClaim"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.create_claim.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.claims.execution_arn}/*/POST/claims"
}

# Allow only this API's GET /claims/{claimId} route to invoke the read function.
resource "aws_lambda_permission" "get_claim_from_api" {
  statement_id  = "AllowApiGatewayInvokeGetClaim"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.get_claim.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.claims.execution_arn}/*/GET/claims/*"
}
