variable "project_name" { type = string }
variable "environment" { type = string }

data "aws_iam_policy_document" "dlm_assume_role" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["dlm.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "dlm" {
  name               = "${var.project_name}-${var.environment}-dlm-role"
  assume_role_policy = data.aws_iam_policy_document.dlm_assume_role.json
  tags               = { Name = "${var.project_name}-${var.environment}-dlm-role" }
}

data "aws_iam_policy_document" "dlm_policy" {
  statement {
    effect = "Allow"
    actions = [
      "ec2:CreateSnapshot", "ec2:CreateTags", "ec2:DeleteSnapshot",
      "ec2:DescribeVolumes", "ec2:DescribeSnapshots",
      "ec2:CopySnapshot", "ec2:ModifySnapshotAttribute",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "dlm" {
  name   = "${var.project_name}-${var.environment}-dlm-policy"
  role   = aws_iam_role.dlm.id
  policy = data.aws_iam_policy_document.dlm_policy.json
}

resource "aws_dlm_lifecycle_policy" "daily_snapshot" {
  description        = "${var.project_name} ${var.environment} daily snapshot - 7 day retention"
  execution_role_arn = aws_iam_role.dlm.arn
  state              = "ENABLED"

  policy_details {
    resource_types = ["VOLUME"]
    target_tags    = { Snapshot = "true" }

    schedule {
      name = "DailySnapshot_03UTC"
      create_rule {
        interval      = 24
        interval_unit = "HOURS"
        times         = ["03:00"]
      }
      retain_rule { count = 7 }
      copy_tags = true
      tags_to_add = {
        SnapshotType = "Daily"
        Environment  = var.environment
      }
    }
  }
  tags = { Name = "${var.project_name}-${var.environment}-dlm" }
}

output "dlm_role_arn" { value = aws_iam_role.dlm.arn }
