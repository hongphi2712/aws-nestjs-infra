variable "aws_region" {
  description = "AWS region"
  type        = string
  default     = "ap-southeast-1"
}

variable "project_name" {
  description = "Project name prefix for all resources"
  type        = string
  default     = "bounty"
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "prod"
}

variable "owner" {
  description = "Owner tag"
  type        = string
  default     = "devops"
}

variable "terraform_deploy_role_arn" {
  description = "IAM role ARN Terraform must assume for all AWS API calls. Create it first with scripts/setup/setup-iam-terraform-deployer.sh."
  type        = string
  default     = "arn:aws:iam::470226123486:role/TerraformDeployRole"
}

# Network
variable "vpc_cidr" {
  description = "VPC CIDR block"
  type        = string
  default     = "10.0.0.0/16"
}

# Instance types
variable "db_instance_type" {
  description = "DB EC2 instance type"
  type        = string
  default     = "t2.micro"
}

variable "cache_instance_type" {
  description = "Cache EC2 instance type"
  type        = string
  default     = "t2.micro"
}

variable "app_instance_type" {
  description = "App EC2 instance type"
  type        = string
  default     = "t2.micro"
}

# SSH
variable "public_key_path" {
  description = "Path to SSH public key (ed25519)"
  type        = string
  default     = "~/.ssh/bounty-key.pub"
}

variable "ssh_allowed_cidr" {
  description = "CIDR for SSH access"
  type        = string
  default     = "0.0.0.0/0"
}

variable "enable_ssh" {
  description = "Enable SSH (true) or SSM-only (false)"
  type        = bool
  default     = false
}

# Application
variable "github_repo_url" {
  description = "GitHub repo URL for app clone"
  type        = string
  default     = "https://github.com/your-org/bounty-workspace.git"
}

variable "app_config_secret_name" {
  description = "AWS SM secret name containing app config"
  type        = string
  default     = "bounty/app-config"
}

variable "web_origin" {
  description = "CORS origin for the web frontend"
  type        = string
  default     = "http://localhost:3000"
}

variable "certbot_domain" {
  description = "Domain name for Route53 alias and ACM cert. Set to '' if not using custom domain."
  type        = string
  default     = ""
}

variable "certbot_email" {
  description = "Email for Let's Encrypt registration"
  type        = string
  default     = "admin@example.com"
}

variable "cors_allowed_origins" {
  description = "Allowed CORS origins for S3 bucket"
  type        = list(string)
  default     = ["http://localhost:3000", "http://localhost:5173"]
}

variable "certificate_arn" {
  description = "ACM certificate ARN for ALB HTTPS listener. If empty, ALB only serves HTTP."
  type        = string
  default     = ""
}

variable "boilerplate_repo_url" {
  description = "GitHub repo URL for NestJS boilerplate to deploy"
  type        = string
  default     = "https://github.com/brocoders/nestjs-boilerplate.git"
}

variable "enable_alb" {
  description = "Deploy app behind ALB (true) or direct public IP (false)"
  type        = bool
  default     = true
}
