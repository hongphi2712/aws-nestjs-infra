variable "project_name" { type = string }
variable "environment" { type = string }
variable "instance_type" { type = string }
variable "subnet_id" { type = string }
variable "security_group_id" { type = string }
variable "iam_instance_profile" { type = string }
variable "user_data" {
  type    = string
  default = ""
}
variable "role" { type = string }
variable "ami_id" { type = string }
variable "enable_eip" {
  type    = bool
  default = false
}
variable "associate_public_ip" {
  type    = bool
  default = true
}
variable "key_name" {
  type    = string
  default = ""
}
variable "root_volume_size" {
  type    = number
  default = 10
}
variable "target_group_arn" {
  type    = string
  default = ""
}

variable "enable_tg_attachment" {
  type    = bool
  default = false
}

locals {
  name = "${var.project_name}-${var.environment}-${var.role}"
}

resource "aws_instance" "main" {
  ami                         = var.ami_id
  instance_type               = var.instance_type
  subnet_id                   = var.subnet_id
  vpc_security_group_ids      = [var.security_group_id]
  key_name                    = var.key_name
  iam_instance_profile        = var.iam_instance_profile
  monitoring                  = false
  associate_public_ip_address = var.associate_public_ip

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled"
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = var.root_volume_size
    delete_on_termination = true
    encrypted             = true
    tags                  = { Snapshot = "true" }
  }

  user_data = var.user_data != "" ? var.user_data : null

  tags = {
    Name = local.name
    Role = var.role
  }

  lifecycle { ignore_changes = [user_data] }
}

resource "aws_eip" "main" {
  count    = var.enable_eip ? 1 : 0
  domain   = "vpc"
  instance = aws_instance.main.id
  tags     = { Name = "${local.name}-eip" }
  lifecycle { prevent_destroy = true }
}

resource "aws_eip_association" "main" {
  count         = var.enable_eip ? 1 : 0
  instance_id   = aws_instance.main.id
  allocation_id = aws_eip.main[0].id
}

# ALB target group attachment → nginx :80
resource "aws_lb_target_group_attachment" "main" {
  count            = var.enable_tg_attachment ? 1 : 0
  target_group_arn = var.target_group_arn
  target_id        = aws_instance.main.id
  port             = 80
}

output "instance_id" { value = aws_instance.main.id }
output "private_ip" { value = aws_instance.main.private_ip }
output "public_ip" { value = var.enable_eip ? aws_eip.main[0].public_ip : aws_instance.main.public_ip }
output "private_dns" { value = aws_instance.main.private_dns }
output "name" { value = local.name }
