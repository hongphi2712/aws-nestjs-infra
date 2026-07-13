variable "project_name" { type = string }
variable "environment" { type = string }
variable "vpc_id" { type = string }
variable "traffic_type" {
  type    = string
  default = "ALL"
}
variable "retention_in_days" {
  type    = number
  default = 14
}

locals {
  name_prefix = "${var.project_name}-${var.environment}"
}

# CloudWatch Log Group for VPC Flow Logs
resource "aws_cloudwatch_log_group" "flow_logs" {
  name              = "/aws/vpc-flow-logs/${local.name_prefix}"
  retention_in_days = var.retention_in_days
  tags              = { Name = "${local.name_prefix}-flow-logs" }
}

# IAM role for Flow Logs publishing
data "aws_iam_policy_document" "flow_logs_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["vpc-flow-logs.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "flow_logs" {
  name               = "${local.name_prefix}-flow-logs-role"
  assume_role_policy = data.aws_iam_policy_document.flow_logs_assume_role.json
  tags               = { Name = "${local.name_prefix}-flow-logs-role" }
}

data "aws_iam_policy_document" "flow_logs_policy" {
  statement {
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogGroups",
      "logs:DescribeLogStreams",
    ]
    resources = ["${aws_cloudwatch_log_group.flow_logs.arn}:*"]
  }
}

resource "aws_iam_role_policy" "flow_logs" {
  name   = "${local.name_prefix}-flow-logs-policy"
  role   = aws_iam_role.flow_logs.id
  policy = data.aws_iam_policy_document.flow_logs_policy.json
}

# Flow Logs resource
resource "aws_flow_log" "main" {
  iam_role_arn    = aws_iam_role.flow_logs.arn
  log_destination = aws_cloudwatch_log_group.flow_logs.arn
  traffic_type    = var.traffic_type
  vpc_id          = var.vpc_id
  tags            = { Name = "${local.name_prefix}-flow-logs" }
}

output "log_group_name" { value = aws_cloudwatch_log_group.flow_logs.name }
output "flow_log_id" { value = aws_flow_log.main.id }
