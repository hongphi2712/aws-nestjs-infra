variable "aws_region" {
  type    = string
  default = "ap-southeast-1"
}

variable "project_name" {
  type    = string
  default = "bounty"
}

variable "environment" {
  type    = string
  default = "staging"
}

variable "owner" {
  type    = string
  default = "devops"
}

variable "terraform_deploy_role_arn" {
  description = "IAM role ARN Terraform must assume for all AWS API calls. Create it first with scripts/setup/setup-iam-terraform-deployer.sh."
  type        = string
  default     = "arn:aws:iam::470226123486:role/TerraformDeployRole"
}

variable "db_instance_type" {
  type    = string
  default = "t2.micro"
}

variable "cache_instance_type" {
  type    = string
  default = "t2.micro"
}

variable "app_instance_type" {
  type    = string
  default = "t2.micro"
}

variable "github_repo_url" {
  type    = string
  default = "https://github.com/your-org/bounty-workspace.git"
}

variable "app_config_secret_name" {
  type    = string
  default = "bounty/app-config"
}

variable "web_origin" {
  type    = string
  default = "http://localhost:3000"
}

variable "certbot_domain" {
  type    = string
  default = ""
}

variable "boilerplate_repo_url" {
  type    = string
  default = "https://github.com/brocoders/nestjs-boilerplate.git"
}

variable "certbot_email" {
  type    = string
  default = "admin@example.com"
}
