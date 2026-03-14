# CloudWatch Alarm for Auto-Ingest Lambda Failure
resource "aws_cloudwatch_metric_alarm" "auto_ingest_errors" {
  alarm_name          = "${var.project_name}-auto-ingest-errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "Errors"
  namespace           = "AWS/Lambda"
  period              = "300" # Evaluate over 5 minutes
  statistic           = "Sum"
  threshold           = "0"
  alarm_description   = "Alarm if the AbuseIPDB auto-ingest Lambda fails"

  dimensions = {
    FunctionName = aws_lambda_function.auto_ingest_lambda.function_name
  }

  alarm_actions = [aws_sns_topic.waf_alerts.arn]
}

# CloudWatch Dashboard
resource "aws_cloudwatch_dashboard" "waf_dashboard" {
  dashboard_name = "${var.project_name}-dashboard"

  dashboard_body = jsonencode({
    widgets = [
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/ApiGateway", "5XXError", "ApiId", aws_apigatewayv2_api.waf_api.id],
            [".", "4XXError", ".", "."]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          title   = "API Gateway Errors"
          period  = 300
        }
      },
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/Lambda", "Errors", "FunctionName", aws_lambda_function.add_ip_lambda.function_name],
            [".", ".", ".", aws_lambda_function.remove_ip_lambda.function_name],
            [".", ".", ".", aws_lambda_function.auto_ingest_lambda.function_name]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          title   = "Lambda Errors"
          period  = 300
        }
      },
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 24
        height = 6
        properties = {
          metrics = [
            ["AWS/WAFV2", "BlockedRequests", "WebACL", aws_wafv2_web_acl.main.name, "Rule", "BlocklistRule"]
          ]
          view    = "timeSeries"
          stacked = false
          region  = var.aws_region
          title   = "WAF Blocked Requests"
          period  = 300
          stat    = "Sum"
        }
      }
    ]
  })
}
