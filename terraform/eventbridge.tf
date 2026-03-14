# SSM Parameter for storing the AbuseIPDB API Key securely
resource "aws_ssm_parameter" "abuseipdb_key" {
  name        = "/${var.project_name}/abuseipdb-key"
  description = "API Key for AbuseIPDB"
  type        = "SecureString"
  value       = "CHANGE_ME_IN_AWS_CONSOLE" # Dummy value

  lifecycle {
    ignore_changes = [value] # Don't overwrite the real key if terraform runs again
  }
}

# Add SSM parameter read permission to Lambda policy
data "aws_iam_policy_document" "lambda_ssm_policy" {
  statement {
    actions   = ["ssm:GetParameter"]
    effect    = "Allow"
    resources = [aws_ssm_parameter.abuseipdb_key.arn]
  }
}

resource "aws_iam_role_policy" "lambda_ssm_attach" {
  name   = "${var.project_name}-lambda-ssm-policy"
  role   = aws_iam_role.lambda_execution_role.id
  policy = data.aws_iam_policy_document.lambda_ssm_policy.json
}

# Archive the Python code
data "archive_file" "auto_ingest_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../backend/auto_ingest"
  output_path = "${path.module}/../backend/dist/auto_ingest.zip"
}

# Lambda Function
resource "aws_lambda_function" "auto_ingest_lambda" {
  filename         = data.archive_file.auto_ingest_zip.output_path
  function_name    = "${var.project_name}-auto-ingest"
  role             = aws_iam_role.lambda_execution_role.arn
  handler          = "app.lambda_handler"
  source_code_hash = data.archive_file.auto_ingest_zip.output_base64sha256
  runtime          = "python3.9"
  timeout          = 60 # Needs more time for external API calls and DynamoDB batch writes

  environment {
    variables = {
      WAF_IP_SET_ID        = aws_wafv2_ip_set.blocklist.id
      WAF_IP_SET_NAME      = aws_wafv2_ip_set.blocklist.name
      DYNAMODB_TABLE       = aws_dynamodb_table.audit_log.name
      SSM_API_KEY_NAME     = aws_ssm_parameter.abuseipdb_key.name
      CONFIDENCE_THRESHOLD = "90"
      LIMIT                = "1000"
    }
  }
}

# EventBridge Rule (Cron schedule)
resource "aws_cloudwatch_event_rule" "every_six_hours" {
  name                = "${var.project_name}-ingest-schedule"
  description         = "Triggers AbuseIPDB ingestion every 6 hours"
  schedule_expression = "rate(6 hours)"
}

resource "aws_cloudwatch_event_target" "trigger_ingest_lambda" {
  rule      = aws_cloudwatch_event_rule.every_six_hours.name
  target_id = "TriggerAutoIngestLambda"
  arn       = aws_lambda_function.auto_ingest_lambda.arn
}

resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.auto_ingest_lambda.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.every_six_hours.arn
}
