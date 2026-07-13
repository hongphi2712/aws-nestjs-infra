variable "project_name" { type = string }
variable "environment" { type = string }
variable "s3_poc_bucket_arn" { type = string }
variable "app_config_secret_name" { type = string }
variable "route53_zone_id" {
  type    = string
  default = ""
}

data "aws_caller_identity" "current" {}

# ==============================================================================
# Common assume-role policy (shared by all 3)
# ==============================================================================

data "aws_iam_policy_document" "ec2_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

# ==============================================================================
# app-role: S3 read/write + Secrets Manager + Route53 + EC2 describe
# ==============================================================================

resource "aws_iam_role" "app" {
  name               = "${var.project_name}-${var.environment}-app-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
  tags               = { Name = "${var.project_name}-${var.environment}-app-role" }
}

data "aws_iam_policy_document" "app_policy" {
  # S3: list buckets
  statement {
    sid       = "S3List"
    effect    = "Allow"
    actions   = ["s3:ListBucket", "s3:GetBucketLocation"]
    resources = [var.s3_poc_bucket_arn]
  }
  # S3: read/write objects
  statement {
    sid       = "S3ReadWrite"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.s3_poc_bucket_arn}/*"]
  }
  # Secrets Manager: app config
  statement {
    sid       = "GetAppConfig"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = ["arn:aws:secretsmanager:*:*:secret:${var.app_config_secret_name}*"]
  }
  # Secrets Manager: GitHub PAT (cho git clone)
  statement {
    sid       = "GetGitHubPAT"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["arn:aws:secretsmanager:*:*:secret:${var.project_name}/github-pat*"]
  }
  # EC2 describe (cho DNS update script)
  statement {
    sid       = "DescribeInstances"
    effect    = "Allow"
    actions   = ["ec2:DescribeInstances", "ec2:DescribeTags"]
    resources = ["*"]
  }
  # Route53 (cho DNS update at boot)
  statement {
    sid       = "Route53Update"
    effect    = "Allow"
    actions   = ["route53:ChangeResourceRecordSets", "route53:GetChange", "route53:ListResourceRecordSets"]
    resources = var.route53_zone_id != "" ? ["arn:aws:route53:::hostedzone/${var.route53_zone_id}"] : ["arn:aws:route53:::hostedzone/*"]
  }
}

resource "aws_iam_role_policy" "app_policy" {
  name   = "${var.project_name}-${var.environment}-app-policy"
  role   = aws_iam_role.app.id
  policy = data.aws_iam_policy_document.app_policy.json
}

resource "aws_iam_role_policy_attachment" "app_ssm" {
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "app_cloudwatch" {
  role       = aws_iam_role.app.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_instance_profile" "app" {
  name = "${var.project_name}-${var.environment}-app-profile"
  role = aws_iam_role.app.name
}

# ==============================================================================
# db-role: Secrets Manager (read db_password) + EC2 describe
# ==============================================================================

resource "aws_iam_role" "db" {
  name               = "${var.project_name}-${var.environment}-db-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
  tags               = { Name = "${var.project_name}-${var.environment}-db-role" }
}

data "aws_iam_policy_document" "db_policy" {
  # Secrets Manager: chỉ đọc app config (cần db_password cho CREATE USER)
  statement {
    sid       = "GetAppConfig"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue"]
    resources = ["arn:aws:secretsmanager:*:*:secret:${var.app_config_secret_name}*"]
  }
  # EC2 describe (cho DNS update)
  statement {
    sid       = "DescribeInstances"
    effect    = "Allow"
    actions   = ["ec2:DescribeInstances", "ec2:DescribeTags"]
    resources = ["*"]
  }
  # Route53 (cho DNS update at boot)
  statement {
    sid       = "Route53Update"
    effect    = "Allow"
    actions   = ["route53:ChangeResourceRecordSets", "route53:GetChange", "route53:ListResourceRecordSets"]
    resources = var.route53_zone_id != "" ? ["arn:aws:route53:::hostedzone/${var.route53_zone_id}"] : ["arn:aws:route53:::hostedzone/*"]
  }
}

resource "aws_iam_role_policy" "db_policy" {
  name   = "${var.project_name}-${var.environment}-db-policy"
  role   = aws_iam_role.db.id
  policy = data.aws_iam_policy_document.db_policy.json
}

resource "aws_iam_role_policy_attachment" "db_ssm" {
  role       = aws_iam_role.db.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "db_cloudwatch" {
  role       = aws_iam_role.db.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_instance_profile" "db" {
  name = "${var.project_name}-${var.environment}-db-profile"
  role = aws_iam_role.db.name
}

# ==============================================================================
# cache-role: EC2 describe + Route53 (tối thiểu)
# ==============================================================================

resource "aws_iam_role" "cache" {
  name               = "${var.project_name}-${var.environment}-cache-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume_role.json
  tags               = { Name = "${var.project_name}-${var.environment}-cache-role" }
}

data "aws_iam_policy_document" "cache_policy" {
  # EC2 describe (cho DNS update)
  statement {
    sid       = "DescribeInstances"
    effect    = "Allow"
    actions   = ["ec2:DescribeInstances", "ec2:DescribeTags"]
    resources = ["*"]
  }
  # Route53 (cho DNS update at boot)
  statement {
    sid       = "Route53Update"
    effect    = "Allow"
    actions   = ["route53:ChangeResourceRecordSets", "route53:GetChange", "route53:ListResourceRecordSets"]
    resources = var.route53_zone_id != "" ? ["arn:aws:route53:::hostedzone/${var.route53_zone_id}"] : ["arn:aws:route53:::hostedzone/*"]
  }
}

resource "aws_iam_role_policy" "cache_policy" {
  name   = "${var.project_name}-${var.environment}-cache-policy"
  role   = aws_iam_role.cache.id
  policy = data.aws_iam_policy_document.cache_policy.json
}

resource "aws_iam_role_policy_attachment" "cache_ssm" {
  role       = aws_iam_role.cache.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy_attachment" "cache_cloudwatch" {
  role       = aws_iam_role.cache.name
  policy_arn = "arn:aws:iam::aws:policy/CloudWatchAgentServerPolicy"
}

resource "aws_iam_instance_profile" "cache" {
  name = "${var.project_name}-${var.environment}-cache-profile"
  role = aws_iam_role.cache.name
}

# ==============================================================================
# Outputs
# ==============================================================================

output "app_instance_profile" { value = aws_iam_instance_profile.app.name }
output "db_instance_profile" { value = aws_iam_instance_profile.db.name }
output "cache_instance_profile" { value = aws_iam_instance_profile.cache.name }
output "app_role_name" { value = aws_iam_role.app.name }
output "db_role_name" { value = aws_iam_role.db.name }
output "cache_role_name" { value = aws_iam_role.cache.name }
