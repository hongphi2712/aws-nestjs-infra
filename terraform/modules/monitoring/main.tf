variable "project_name" { type = string }
variable "environment" { type = string }
variable "instance_ids" { type = map(string) } # { db, cache, app }

locals {
  instances = var.instance_ids
}

resource "aws_cloudwatch_metric_alarm" "instance_unreachable" {
  for_each = local.instances

  alarm_name          = "${var.project_name}-${var.environment}-unreachable-${each.key}"
  alarm_description   = "${each.key} status check failed"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 2
  threshold           = 1
  metric_name         = "StatusCheckFailed"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Maximum"
  treat_missing_data  = "breaching"
  dimensions          = { InstanceId = each.value }
  alarm_actions       = []
  ok_actions          = []
  tags                = { Name = "${var.project_name}-${var.environment}-unreachable-${each.key}" }
}

resource "aws_cloudwatch_metric_alarm" "cpu_high" {
  for_each = local.instances

  alarm_name          = "${var.project_name}-${var.environment}-cpu-high-${each.key}"
  alarm_description   = "${each.key} CPU > 80% sustained for 10 min"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 10
  threshold           = 80
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 60
  statistic           = "Average"
  treat_missing_data  = "missing"
  dimensions          = { InstanceId = each.value }
  alarm_actions       = []
  ok_actions          = []
  tags                = { Name = "${var.project_name}-${var.environment}-cpu-high-${each.key}" }
}

output "alarm_arns" {
  value = {
    unreachable = { for k, v in aws_cloudwatch_metric_alarm.instance_unreachable : k => v.arn }
    cpu_high    = { for k, v in aws_cloudwatch_metric_alarm.cpu_high : k => v.arn }
  }
}
