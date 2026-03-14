resource "aws_sns_topic" "waf_alerts" {
  name = "${var.project_name}-alerts"
}

resource "aws_ssm_parameter" "alert_email" {
  name        = "/${var.project_name}/alert-email"
  description = "Email address for WAF alerts"
  type        = "String"
  value       = "email@email.com" # Dummy value

  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_sns_topic_subscription" "email_alert" {
  topic_arn = aws_sns_topic.waf_alerts.arn
  protocol  = "email"
  endpoint  = aws_ssm_parameter.alert_email.value
}
