variable "project_name" { type = string }
variable "environment" { type = string }
variable "instance_ids" { type = map(string) } # { db, cache, app }
variable "aws_region" { type = string }
variable "lambda_source_file" { type = string }

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# SNS Topic
resource "aws_sns_topic" "auto_stop" {
  name = "${local.name_prefix}-auto-stop"
  tags = { Name = "${local.name_prefix}-auto-stop" }
}

# Lambda IAM
data "aws_iam_policy_document" "lambda_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "lambda" {
  name               = "${local.name_prefix}-lambda-auto-stop"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume.json
  tags               = { Name = "${local.name_prefix}-lambda-auto-stop" }
}

data "aws_iam_policy_document" "lambda_policy" {
  statement {
    effect    = "Allow"
    actions   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["arn:aws:logs:*:*:*"]
  }
  statement {
    effect    = "Allow"
    actions   = ["ec2:DescribeInstances"]
    resources = ["*"]
  }
  statement {
    effect  = "Allow"
    actions = ["ec2:StopInstances"]
    resources = [
      "arn:aws:ec2:*:*:instance/${var.instance_ids.db}",
      "arn:aws:ec2:*:*:instance/${var.instance_ids.cache}",
      "arn:aws:ec2:*:*:instance/${var.instance_ids.app}",
    ]
  }
}

resource "aws_iam_role_policy" "lambda" {
  name   = "${local.name_prefix}-lambda-auto-stop-policy"
  role   = aws_iam_role.lambda.id
  policy = data.aws_iam_policy_document.lambda_policy.json
}

# Lambda
data "archive_file" "lambda_zip" {
  type        = "zip"
  source_file = var.lambda_source_file
  output_path = "${abspath(var.lambda_source_file)}.zip"
}

resource "aws_lambda_function" "auto_stop" {
  function_name    = "${local.name_prefix}-auto-stop"
  role             = aws_iam_role.lambda.arn
  handler          = "auto_stop.handler"
  runtime          = "python3.12"
  timeout          = 60
  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256
  environment {
    variables = {
      PROJECT_NAME = var.project_name
      TF_REGION    = var.aws_region
    }
  }
  tags       = { Name = "${local.name_prefix}-auto-stop" }
  depends_on = [aws_iam_role_policy.lambda]
}

resource "aws_sns_topic_subscription" "lambda" {
  topic_arn = aws_sns_topic.auto_stop.arn
  protocol  = "lambda"
  endpoint  = aws_lambda_function.auto_stop.arn
}

resource "aws_lambda_permission" "sns" {
  statement_id  = "AllowSNSInvoke"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.auto_stop.function_name
  principal     = "sns.amazonaws.com"
  source_arn    = aws_sns_topic.auto_stop.arn
}

# Sub-alarms: CPU < 5% for 2h
locals {
  sub_alarms = {
    for k, id in var.instance_ids : k => {
      alarm_name  = "${local.name_prefix}-idle-${k}"
      instance_id = id
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "idle" {
  for_each = local.sub_alarms

  alarm_name          = each.value.alarm_name
  alarm_description   = "${each.key} idle (CPU < 5% / 2h)"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 24
  threshold           = 5
  metric_name         = "CPUUtilization"
  namespace           = "AWS/EC2"
  period              = 300
  statistic           = "Average"
  treat_missing_data  = "notBreaching"
  dimensions          = { InstanceId = each.value.instance_id }
  alarm_actions       = []
  ok_actions          = []
  tags                = { Name = each.value.alarm_name }
}

# Composite alarm: ALL 3 idle
resource "aws_cloudwatch_composite_alarm" "idle_all" {
  alarm_name        = "${local.name_prefix}-idle-all"
  alarm_description = "All 3 instances idle — triggers auto-stop Lambda"
  alarm_rule = join(" AND ", [
    for a in aws_cloudwatch_metric_alarm.idle : "ALARM(${a.alarm_name})"
  ])
  alarm_actions = [aws_sns_topic.auto_stop.arn]
  ok_actions    = []
  tags          = { Name = "${local.name_prefix}-idle-all" }
}
