terraform {
  required_version = ">= 1.6.0"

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
    #   -backend-config="dynamodb_table=bounty-tf-lock"
  }
}

provider "aws" {
  region  = var.aws_region
  profile = "terraform-deployer"

  assume_role {
    role_arn     = "arn:aws:iam::470226123486:role/TerraformDeployRole"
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
