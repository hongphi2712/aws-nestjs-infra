terraform {
  required_version = ">= 1.10.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.30"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }

  backend "s3" {
    # Set via -backend-config during terraform init
    # Example:
    # terraform init \
    #   -backend-config="bucket=bounty-tf-state-<your-name>" \
    #   -backend-config="key=bounty-infra/prod.tfstate" \
    #   -backend-config="region=ap-southeast-1" \
    #   -backend-config="use_lockfile=true"
  }
}

provider "aws" {
  region = var.aws_region

  assume_role {
    role_arn     = var.terraform_deploy_role_arn
    session_name = "TerraformSession"
  }

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
      Owner       = var.owner
    }
  }
}
