###############################################################################
# Staging Environment - aws-platform-infra
# Separate VPC (10.1.0.0/16), 3 EC2, isolated Route53 zone
# Shares IAM roles and SM secret with prod for simplicity
###############################################################################

locals {
  project_name = var.project_name
  env          = var.environment
}

# ==============================================================================
# Data sources (shared resources from prod)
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

# ==============================================================================
# Networking (separate VPC 10.1.0.0/16)
# ==============================================================================

module "networking" {
  source                  = "../modules/networking"
  project_name            = local.project_name
  environment             = local.env
  aws_region              = var.aws_region
  vpc_cidr                = "10.1.0.0/16"
  enable_ssh              = false
  ssh_allowed_cidr        = "0.0.0.0/0"
  allow_direct_app_access = true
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
# IAM (use shared instances, data sources)
# ==============================================================================

data "aws_iam_instance_profile" "app" {
  name = "${var.project_name}-prod-app-profile"
}

data "aws_iam_instance_profile" "db" {
  name = "${var.project_name}-prod-db-profile"
}

data "aws_iam_instance_profile" "cache" {
  name = "${var.project_name}-prod-cache-profile"
}

# ==============================================================================
# EC2 #1 — Database
# ==============================================================================

module "db" {
  source               = "../modules/ec2"
  project_name         = local.project_name
  environment          = local.env
  instance_type        = var.db_instance_type
  subnet_id            = module.networking.public_subnet_a_id
  security_group_id    = module.networking.db_sg_id
  iam_instance_profile = data.aws_iam_instance_profile.db.name
  role                 = "db"
  ami_id               = data.aws_ami.ubuntu_24_04.id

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
# EC2 #2 — Cache
# ==============================================================================

module "cache" {
  source               = "../modules/ec2"
  project_name         = local.project_name
  environment          = local.env
  instance_type        = var.cache_instance_type
  subnet_id            = module.networking.public_subnet_b_id
  security_group_id    = module.networking.cache_sg_id
  iam_instance_profile = data.aws_iam_instance_profile.cache.name
  role                 = "cache"
  ami_id               = data.aws_ami.ubuntu_24_04.id

  user_data = templatefile("${path.module}/../scripts/user-data-cache.sh", {
    region            = var.aws_region
    project_name      = local.project_name
    route53_zone_id   = module.dns.zone_id
    dns_update_script = file("${path.module}/../scripts/update-dns-record.sh")
    dns_service_file  = file("${path.module}/../scripts/systemd/bounty-dns.service")
  })
}

# ==============================================================================
# EC2 #3 — Application
# ==============================================================================

module "app" {
  source               = "../modules/ec2"
  project_name         = local.project_name
  environment          = local.env
  instance_type        = var.app_instance_type
  subnet_id            = module.networking.public_subnet_a_id
  security_group_id    = module.networking.app_sg_id
  iam_instance_profile = data.aws_iam_instance_profile.app.name
  role                 = "app"
  ami_id               = data.aws_ami.ubuntu_24_04.id
  enable_eip           = true

  user_data = templatefile("${path.module}/../scripts/user-data-app.sh", {
    region                 = var.aws_region
    project_name           = local.project_name
    s3_bucket_name         = "${var.project_name}-staging-poc"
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
# DNS (Route53 Private Zone)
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
# Backup (DLM Snapshots)
# ==============================================================================

module "backup" {
  source       = "../modules/backup"
  project_name = local.project_name
  environment  = local.env
}

# ==============================================================================
# Monitoring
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
# Auto-Stop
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

# ==============================================================================
# Outputs
# ==============================================================================

output "app_public_ip" { value = module.app.public_ip }
output "instance_ids" {
  value = {
    db    = module.db.instance_id
    cache = module.cache.instance_id
    app   = module.app.instance_id
  }
}
output "ssm_commands" {
  value = {
    db    = "aws ssm start-session --target ${module.db.instance_id}"
    cache = "aws ssm start-session --target ${module.cache.instance_id}"
    app   = "aws ssm start-session --target ${module.app.instance_id}"
  }
}
