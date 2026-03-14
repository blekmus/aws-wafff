# Archive the Python code for deployment
data "archive_file" "add_ip_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../backend/add_ip"
  output_path = "${path.module}/../backend/dist/add_ip.zip"
}

data "archive_file" "remove_ip_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../backend/remove_ip"
  output_path = "${path.module}/../backend/dist/remove_ip.zip"
}

data "archive_file" "list_ips_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../backend/list_ips"
  output_path = "${path.module}/../backend/dist/list_ips.zip"
}

# --- add_ip Lambda ---
resource "aws_lambda_function" "add_ip_lambda" {
  filename         = data.archive_file.add_ip_zip.output_path
  function_name    = "${var.project_name}-add-ip"
  role             = aws_iam_role.lambda_execution_role.arn
  handler          = "app.lambda_handler"
  source_code_hash = data.archive_file.add_ip_zip.output_base64sha256
  runtime          = "python3.9"
  timeout          = 10

  environment {
    variables = {
      WAF_IP_SET_ID   = aws_wafv2_ip_set.blocklist.id
      WAF_IP_SET_NAME = aws_wafv2_ip_set.blocklist.name
      DYNAMODB_TABLE  = aws_dynamodb_table.audit_log.name
      SNS_TOPIC_ARN   = aws_sns_topic.waf_alerts.arn
    }
  }
}

# --- remove_ip Lambda ---
resource "aws_lambda_function" "remove_ip_lambda" {
  filename         = data.archive_file.remove_ip_zip.output_path
  function_name    = "${var.project_name}-remove-ip"
  role             = aws_iam_role.lambda_execution_role.arn
  handler          = "app.lambda_handler"
  source_code_hash = data.archive_file.remove_ip_zip.output_base64sha256
  runtime          = "python3.9"
  timeout          = 10

  environment {
    variables = {
      WAF_IP_SET_ID   = aws_wafv2_ip_set.blocklist.id
      WAF_IP_SET_NAME = aws_wafv2_ip_set.blocklist.name
      DYNAMODB_TABLE  = aws_dynamodb_table.audit_log.name
    }
  }
}

# --- list_ips Lambda ---
resource "aws_lambda_function" "list_ips_lambda" {
  filename         = data.archive_file.list_ips_zip.output_path
  function_name    = "${var.project_name}-list-ips"
  role             = aws_iam_role.lambda_execution_role.arn
  handler          = "app.lambda_handler"
  source_code_hash = data.archive_file.list_ips_zip.output_base64sha256
  runtime          = "python3.9"
  timeout          = 10

  environment {
    variables = {
      WAF_IP_SET_ID   = aws_wafv2_ip_set.blocklist.id
      WAF_IP_SET_NAME = aws_wafv2_ip_set.blocklist.name
    }
  }
}

# --- API Gateway Integration ---

# POST /block (add_ip)
resource "aws_apigatewayv2_integration" "add_ip_integration" {
  api_id             = aws_apigatewayv2_api.waf_api.id
  integration_type   = "AWS_PROXY"
  integration_method = "POST"
  integration_uri    = aws_lambda_function.add_ip_lambda.invoke_arn
}

resource "aws_apigatewayv2_route" "add_ip_route" {
  api_id    = aws_apigatewayv2_api.waf_api.id
  route_key = "POST /block"
  target    = "integrations/${aws_apigatewayv2_integration.add_ip_integration.id}"
}

resource "aws_lambda_permission" "api_gw_add_ip" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.add_ip_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.waf_api.execution_arn}/*/*"
}

# DELETE /block/{ip} (remove_ip)
resource "aws_apigatewayv2_integration" "remove_ip_integration" {
  api_id             = aws_apigatewayv2_api.waf_api.id
  integration_type   = "AWS_PROXY"
  integration_method = "POST" # API GW integration method to lambda
  integration_uri    = aws_lambda_function.remove_ip_lambda.invoke_arn
}

resource "aws_apigatewayv2_route" "remove_ip_route" {
  api_id    = aws_apigatewayv2_api.waf_api.id
  route_key = "DELETE /block/{ip}"
  target    = "integrations/${aws_apigatewayv2_integration.remove_ip_integration.id}"
}

resource "aws_lambda_permission" "api_gw_remove_ip" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.remove_ip_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.waf_api.execution_arn}/*/*"
}

# GET /block (list_ips)
resource "aws_apigatewayv2_integration" "list_ips_integration" {
  api_id             = aws_apigatewayv2_api.waf_api.id
  integration_type   = "AWS_PROXY"
  integration_method = "POST"
  integration_uri    = aws_lambda_function.list_ips_lambda.invoke_arn
}

resource "aws_apigatewayv2_route" "list_ips_route" {
  api_id    = aws_apigatewayv2_api.waf_api.id
  route_key = "GET /block"
  target    = "integrations/${aws_apigatewayv2_integration.list_ips_integration.id}"
}

resource "aws_lambda_permission" "api_gw_list_ips" {
  statement_id  = "AllowExecutionFromAPIGateway"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.list_ips_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_apigatewayv2_api.waf_api.execution_arn}/*/*"
}
