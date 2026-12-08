variable "prefix" { type = string }
variable "region" { type = string }
variable "alert_email" { type = string }
variable "alert_cpu_pct" { type = number }
variable "alert_5xx_per_min" { type = number }
variable "log_retention_days" { type = number }
variable "monthly_budget_usd" { type = number }
variable "enable_budget" { type = bool }
variable "alb_arn_suffix" { type = string }
variable "tg_arn_suffix" { type = string }
variable "asg_name" { type = string }

resource "aws_sns_topic" "alerts" { name = "${var.prefix}-alerts" }

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email" # подтверди подписку в письме от AWS
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_log_group" "pods" {
  name              = "/${var.prefix}/pods"
  retention_in_days = var.log_retention_days
}

resource "aws_cloudwatch_log_group" "db" {
  name              = "/${var.prefix}/db"
  retention_in_days = var.log_retention_days
}

locals { actions = [aws_sns_topic.alerts.arn] }

# 1) CPU агентов > 70% (вариант)
resource "aws_cloudwatch_metric_alarm" "cpu" {
  alarm_name          = "${var.prefix}-asg-cpu-high"
  alarm_description   = "Average CPU of k3s agents above ${var.alert_cpu_pct}% (variant alert_cpu_pct)"
  namespace           = "AWS/EC2"
  metric_name         = "CPUUtilization"
  dimensions          = { AutoScalingGroupName = var.asg_name }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 3
  threshold           = var.alert_cpu_pct
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

# 2) 5xx в минуту > 5 (вариант): ошибки приложения + ошибки самого ALB
resource "aws_cloudwatch_metric_alarm" "http_5xx" {
  alarm_name          = "${var.prefix}-alb-5xx"
  alarm_description   = "More than ${var.alert_5xx_per_min} 5xx per minute (variant alert_5xx_per_min)"
  threshold           = var.alert_5xx_per_min
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.actions
  ok_actions          = local.actions
  metric_query {
    id          = "e1"
    expression  = "FILL(m1,0)+FILL(m2,0)"
    label       = "5xx per minute"
    return_data = true
  }
  metric_query {
    id = "m1"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }
  metric_query {
    id = "m2"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_ELB_5XX_Count"
      dimensions  = { LoadBalancer = var.alb_arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }
}

# 3) нездоровые targets
resource "aws_cloudwatch_metric_alarm" "unhealthy" {
  alarm_name          = "${var.prefix}-unhealthy-targets"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  dimensions          = { TargetGroup = var.tg_arn_suffix, LoadBalancer = var.alb_arn_suffix }
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

# 4) p95 задержки > 500 мс
resource "aws_cloudwatch_metric_alarm" "p95" {
  alarm_name          = "${var.prefix}-p95-latency"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "TargetResponseTime"
  dimensions          = { LoadBalancer = var.alb_arn_suffix }
  extended_statistic  = "p95"
  period              = 60
  evaluation_periods  = 3
  threshold           = 0.5
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.actions
  ok_actions          = local.actions
}

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = "${var.prefix}-overview"
  dashboard_body = jsonencode({
    widgets = [
      { type = "metric", x = 0, y = 0, width = 12, height = 6, properties = {
        title = "ALB requests and 5xx per minute", region = var.region, stat = "Sum", period = 60,
        metrics = [
          ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", var.alb_arn_suffix],
          [".", "HTTPCode_Target_5XX_Count", ".", "."],
          [".", "HTTPCode_ELB_5XX_Count", ".", "."]
        ] } },
      { type = "metric", x = 12, y = 0, width = 12, height = 6, properties = {
        title = "Latency p95 (s)", region = var.region, period = 60,
        metrics = [["AWS/ApplicationELB", "TargetResponseTime", "LoadBalancer", var.alb_arn_suffix, { stat = "p95" }]] } },
      { type = "metric", x = 0, y = 6, width = 12, height = 6, properties = {
        title = "Agents: CPU % and instances in service", region = var.region, period = 60,
        metrics = [
          ["AWS/EC2", "CPUUtilization", "AutoScalingGroupName", var.asg_name, { stat = "Average" }],
          ["AWS/AutoScaling", "GroupInServiceInstances", "AutoScalingGroupName", var.asg_name, { stat = "Maximum", yAxis = "right" }]
        ] } },
      { type = "metric", x = 12, y = 6, width = 12, height = 6, properties = {
        title = "Targets healthy / unhealthy", region = var.region, stat = "Maximum", period = 60,
        metrics = [
          ["AWS/ApplicationELB", "HealthyHostCount", "TargetGroup", var.tg_arn_suffix, "LoadBalancer", var.alb_arn_suffix],
          [".", "UnHealthyHostCount", ".", ".", ".", "."]
        ] } },
      { type = "metric", x = 0, y = 12, width = 12, height = 6, properties = {
        title = "DB data disk used %", region = var.region, period = 300,
        metrics = [[{ id = "e1", expression = "SEARCH('{${var.prefix}/db,InstanceId,device,fstype,path} MetricName=\"disk_used_percent\"', 'Average', 300)" }]] } }
    ]
  })
}

# Сохранённый запрос Logs Insights: один request_id (= X-Amzn-Trace-Id от ALB) в логах подов
resource "aws_cloudwatch_query_definition" "trace" {
  name            = "${var.prefix}/trace-request-id"
  log_group_names = [aws_cloudwatch_log_group.pods.name]
  query_string    = -EOT
    fields @timestamp, kubernetes.pod_name, kubernetes.host, method, path, status, duration_ms, request_id
    | filter request_id like /PASTE-TRACE-ID-HERE/
    | sort @timestamp asc
  EOT
}

# AWS Budgets в Learner Lab недоступен: enable_budget = false, вместо него счётчик лабы
resource "aws_budgets_budget" "monthly" {
  count        = var.enable_budget ? 1 : 0
  name         = "${var.prefix}-monthly"
  budget_type  = "COST"
  limit_amount = tostring(var.monthly_budget_usd)
  limit_unit   = "USD"
  time_unit    = "MONTHLY"
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }
  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }
}

output "sns_topic_arn" { value = aws_sns_topic.alerts.arn }
