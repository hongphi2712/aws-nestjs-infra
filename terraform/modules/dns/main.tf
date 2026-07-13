variable "project_name" { type = string }
variable "environment" { type = string }
variable "vpc_id" { type = string }
variable "db_private_ip" { type = string }
variable "cache_private_ip" { type = string }
variable "app_private_ip" { type = string, default = "" }

locals {
  zone_name = var.environment == "prod" ? "bounty.internal" : "bounty-${var.environment}.internal"
}

resource "aws_route53_zone" "internal" {
  name = "${local.zone_name}."
  vpc { vpc_id = var.vpc_id }
  tags = {
    Name    = "${var.project_name}-${var.environment}-zone"
    Purpose = "service-discovery"
  }
}

resource "aws_route53_record" "db" {
  zone_id = aws_route53_zone.internal.zone_id
  name    = "db.${local.zone_name}"
  type    = "A"
  ttl     = 60
  records = [var.db_private_ip]
}

resource "aws_route53_record" "cache" {
  zone_id = aws_route53_zone.internal.zone_id
  name    = "cache.${local.zone_name}"
  type    = "A"
  ttl     = 60
  records = [var.cache_private_ip]
}

resource "aws_route53_record" "app" {
  count   = var.app_private_ip != "" ? 1 : 0
  zone_id = aws_route53_zone.internal.zone_id
  name    = "app.${local.zone_name}"
  type    = "A"
  ttl     = 60
  records = [var.app_private_ip]
}

output "zone_id" { value = aws_route53_zone.internal.zone_id }
output "zone_name" { value = local.zone_name }
output "db_host" { value = "db.${local.zone_name}" }
output "cache_host" { value = "cache.${local.zone_name}" }
