###############################################################################
# Production Environment - aws-platform-infra
# Deploys 3 EC2 instances (db, cache, app) with ALB + full monitoring
###############################################################################

locals {
  project_name = var.project_name
  env          = var.environment
}

# ==============================================================================
# Data sources
# ==============================================================================

data "aws_ami" "ubuntu_24_04" {
  most_recent = true
  owners      = ["099720109477"]
  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

data "aws_secretsmanager_secret_version" "app_config" {
  secret_id = var.app_config_secret_name
}

locals {
  _required_keys = ["master_key", "jwt_secret", "db_password", "db_migrator_password"]
  _missing_keys  = setsubtract(local._required_keys, keys(jsondecode(data.aws_secretsmanager_secret_version.app_config.secret_string)))
}

# ==============================================================================
# Networking (VPC, subnets, SGs)
# ==============================================================================

module "networking" {
  source                  = "../modules/networking"
  project_name            = local.project_name
  environment             = local.env
  aws_region              = var.aws_region
  vpc_cidr                = var.vpc_cidr
  enable_ssh              = var.enable_ssh
  ssh_allowed_cidr        = var.ssh_allowed_cidr
  allow_direct_app_access = false
}

# ==============================================================================
# VPC Flow Logs
# ==============================================================================

module "flow_logs" {
  source       = "../modules/flow-logs"
  project_name = local.project_name
  environment  = local.env
  vpc_id       = module.networking.vpc_id
}

# ==============================================================================
# IAM (3 separate roles: app, db, cache)
# ==============================================================================

module "iam" {
  source                 = "../modules/iam"
  project_name           = local.project_name
  environment            = local.env
  s3_poc_bucket_arn      = module.storage.bucket_arn
  app_config_secret_name = var.app_config_secret_name
  route53_zone_id        = module.dns.zone_id
}

# ==============================================================================
# Storage (S3 PoC bucket)
# ==============================================================================

module "storage" {
  source               = "../modules/storage"
  project_name         = local.project_name
  environment          = local.env
  cors_allowed_origins = var.cors_allowed_origins
}

# ==============================================================================
# EC2 #1 — Database (Postgres + Mongo)
# ==============================================================================

module "db" {
  source               = "../modules/ec2"
  project_name         = local.project_name
  environment          = local.env
  instance_type        = var.db_instance_type
  subnet_id            = module.networking.public_subnet_a_id
  security_group_id    = module.networking.db_sg_id
  iam_instance_profile = module.iam.db_instance_profile
  role                 = "db"
  ami_id               = data.aws_ami.ubuntu_24_04.id
  key_name             = aws_key_pair.main.key_name
  associate_public_ip  = true

  user_data = templatefile("${path.module}/../scripts/user-data-db.sh", {
    region                 = var.aws_region
    project_name           = local.project_name
    app_config_secret_name = var.app_config_secret_name
    route53_zone_id        = module.dns.zone_id
    dns_update_script      = file("${path.module}/../scripts/update-dns-record.sh")
    dns_service_file       = file("${path.module}/../scripts/systemd/bounty-dns.service")
  })
}

# ==============================================================================
# EC2 #2 — Cache (Redis + RabbitMQ + MailHog)
# ==============================================================================

module "cache" {
  source               = "../modules/ec2"
  project_name         = local.project_name
  environment          = local.env
  instance_type        = var.cache_instance_type
  subnet_id            = module.networking.public_subnet_b_id
  security_group_id    = module.networking.cache_sg_id
  iam_instance_profile = module.iam.cache_instance_profile
  role                 = "cache"
  ami_id               = data.aws_ami.ubuntu_24_04.id
  key_name             = aws_key_pair.main.key_name
  associate_public_ip  = true

  user_data = templatefile("${path.module}/../scripts/user-data-cache.sh", {
    region            = var.aws_region
    project_name      = local.project_name
    route53_zone_id   = module.dns.zone_id
    dns_update_script = file("${path.module}/../scripts/update-dns-record.sh")
    dns_service_file  = file("${path.module}/../scripts/systemd/bounty-dns.service")
  })
}

# ==============================================================================
# SSH Key Pair
# ==============================================================================

resource "aws_key_pair" "main" {
  key_name   = "${local.project_name}-${local.env}-key"
  public_key = file(var.public_key_path)
  tags       = { Name = "${local.project_name}-${local.env}-key" }
}

# ==============================================================================
# DNS (Route53 Private Zone for service discovery)
# ==============================================================================

module "dns" {
  source           = "../modules/dns"
  project_name     = local.project_name
  environment      = local.env
  vpc_id           = module.networking.vpc_id
  db_private_ip    = module.db.private_ip
  cache_private_ip = module.cache.private_ip
  app_private_ip   = module.app.private_ip
}

# ==============================================================================
# ALB (Application Load Balancer) — terminates TLS, forwards to app
# ==============================================================================

module "alb" {
  source            = "../modules/alb"
  project_name      = local.project_name
  environment       = local.env
  vpc_id            = module.networking.vpc_id
  public_subnet_ids = module.networking.public_subnet_ids
  app_sg_id         = module.networking.app_sg_id
  certificate_arn   = var.certificate_arn
  domain_name       = var.certbot_domain
}

# Allow ALB → nginx :80 on app EC2
resource "aws_security_group_rule" "app_from_alb" {
  type                     = "ingress"
  from_port                = 80
  to_port                  = 80
  protocol                 = "tcp"
  security_group_id        = module.networking.app_sg_id
  source_security_group_id = module.alb.alb_sg_id
  description              = "nginx HTTP from ALB only"
}

# ==============================================================================
# EC2 #3 — Application (NestJS + Vite + nginx, behind ALB)
# ==============================================================================

module "app" {
  source               = "../modules/ec2"
  project_name         = local.project_name
  environment          = local.env
  instance_type        = var.app_instance_type
  subnet_id            = module.networking.public_subnet_a_id
  security_group_id    = module.networking.app_sg_id
  iam_instance_profile = module.iam.app_instance_profile
  role                 = "app"
  ami_id               = data.aws_ami.ubuntu_24_04.id
  key_name             = aws_key_pair.main.key_name
  associate_public_ip  = true
  target_group_arn     = module.alb.target_group_arn
  enable_tg_attachment = true

  user_data = templatefile("${path.module}/../scripts/user-data-app.sh", {
    region                 = var.aws_region
    project_name           = local.project_name
    s3_bucket_name         = module.storage.bucket_name
    boilerplate_repo_url   = var.boilerplate_repo_url
    app_config_secret_name = var.app_config_secret_name
    db_host                = module.dns.db_host
    cache_host             = module.dns.cache_host
    route53_zone_id        = module.dns.zone_id
    dns_update_script      = file("${path.module}/../scripts/update-dns-record.sh")
    dns_service_file       = file("${path.module}/../scripts/systemd/bounty-dns.service")
    web_origin             = var.web_origin
  })
}

# ==============================================================================
# Backup (DLM Snapshots)
# ==============================================================================

module "backup" {
  source       = "../modules/backup"
  project_name = local.project_name
  environment  = local.env
}

# ==============================================================================
# Monitoring (CloudWatch Alarms)
# ==============================================================================

module "monitoring" {
  source       = "../modules/monitoring"
  project_name = local.project_name
  environment  = local.env
  instance_ids = {
    db    = module.db.instance_id
    cache = module.cache.instance_id
    app   = module.app.instance_id
  }
}

# ==============================================================================
# Auto-Stop (Lambda + Composite Alarm)
# ==============================================================================

module "auto_stop" {
  source       = "../modules/auto-stop"
  project_name = local.project_name
  environment  = local.env
  aws_region   = var.aws_region
  instance_ids = {
    db    = module.db.instance_id
    cache = module.cache.instance_id
    app   = module.app.instance_id
  }
  lambda_source_file = "${path.module}/../../lambda/auto-stop/auto_stop.py"
}
