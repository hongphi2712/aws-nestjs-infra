output "app_public_ip" {
  description = "App instance public IP"
  value       = module.app.public_ip
}

output "app_dns_name" {
  description = "App domain name (empty if not configured)"
  value       = var.certbot_domain != "" ? var.certbot_domain : module.alb.alb_dns_name
}

output "app_url" {
  description = "App URL"
  value       = var.certbot_domain != "" ? "https://${var.certbot_domain}" : "http://${module.alb.alb_dns_name}"
}

output "db_private_dns" {
  description = "DB private DNS (service discovery)"
  value       = module.dns.db_host
}

output "cache_private_dns" {
  description = "Cache private DNS (service discovery)"
  value       = module.dns.cache_host
}

output "instance_ids" {
  description = "All EC2 instance IDs"
  value = {
    db    = module.db.instance_id
    cache = module.cache.instance_id
    app   = module.app.instance_id
  }
}

output "iam_roles" {
  description = "IAM roles assigned to each EC2 (least privilege)"
  value = {
    app   = module.iam.app_role_name
    db    = module.iam.db_role_name
    cache = module.iam.cache_role_name
  }
}

output "s3_bucket" {
  description = "S3 PoC bucket name"
  value       = module.storage.bucket_name
}

output "vpc_id" {
  description = "VPC ID"
  value       = module.networking.vpc_id
}

output "flow_logs" {
  description = "VPC Flow Logs configuration"
  value = {
    log_group   = module.flow_logs.log_group_name
    flow_log_id = module.flow_logs.flow_log_id
  }
}

output "alb_dns_name" {
  description = "ALB DNS name (CNAME target for custom domain)"
  value       = module.alb.alb_dns_name
}

output "alb_zone_id" {
  description = "ALB hosted zone ID (for Route53 alias records)"
  value       = module.alb.alb_zone_id
}

output "assume_role_arn" {
  description = "IAM role used by Terraform provider (AssumeRole)"
  value       = var.terraform_deploy_role_arn
}

output "security_groups" {
  description = "Security Group IDs"
  value = {
    app   = module.networking.app_sg_id
    db    = module.networking.db_sg_id
    cache = module.networking.cache_sg_id
  }
}

output "ssm_commands" {
  description = "SSM commands for EC2 access (SSH is disabled)"
  value = {
    db    = "aws ssm start-session --target ${module.db.instance_id}"
    cache = "aws ssm start-session --target ${module.cache.instance_id}"
    app   = "aws ssm start-session --target ${module.app.instance_id}"
  }
}

output "estimated_monthly_cost" {
  description = "Estimated monthly cost"
  value       = "~$36.80/mo (3×t2.micro $25.40 + EBS $2.40 + DLM $5.50 + CW $0.50 + Data $1.00 + FlowLogs $2.00)"
}

output "app_config_secret_keys" {
  description = "Keys present in app-config secret (values NOT included — only key names for sanity check)"
  value       = sort(keys(jsondecode(data.aws_secretsmanager_secret_version.app_config.secret_string)))
  sensitive   = true
}
