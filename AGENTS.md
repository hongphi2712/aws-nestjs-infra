# AGENTS.md — bounty-infra

Infrastructure-as-Code project for the Bounty Bug Bounty Platform.
Manages AWS infrastructure for 9-domain NestJS monolith across 3 EC2 instances.

## Auth flow

```
User (access key + MFA) → sts:AssumeRole → TerraformDeployRole (temporary credentials)
```

Terraform provider tự động assume role. User `terraform-deployer` chỉ có quyền `sts:AssumeRole`.

## Quick reference

```bash
# Setup IAM (1 lần duy nhất, cần root session)
bash scripts/setup/setup-iam-terraform-deployer.sh

# Terraform prod
export AWS_PROFILE=terraform-deployer
cd terraform/prod
terraform init \
  -backend-config="bucket=bounty-tf-state-<your-name>" \
  -backend-config="key=bounty-infra/prod.tfstate" \
  -backend-config="region=ap-southeast-1" \
  -backend-config="dynamodb_table=bounty-tf-lock" \
  -backend-config="profile=$AWS_PROFILE"
terraform plan -out=tfplan
terraform apply tfplan

# SSM sessions
aws ssm start-session --target <instance-id>

# Docker local dev
docker compose -f docker/docker-compose.yml up -d
```

## Architecture

See [docs/ARCHITECTURE.md](./docs/ARCHITECTURE.md) for full diagrams.
