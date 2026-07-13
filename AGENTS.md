# AGENTS.md - aws-platform-infra

Infrastructure-as-Code project for a production-ready AWS application platform.
Manages AWS infrastructure for a NestJS application stack across 3 EC2 instances.

## Auth flow

```
User (access key + MFA) → sts:AssumeRole → TerraformDeployRole (temporary credentials)
```

Provider và S3 backend assume `TerraformDeployRole`. Role này phải được tạo trước bằng `scripts/setup/setup-iam-terraform-deployer.sh`; user/profile gốc chỉ cần quyền `sts:AssumeRole`.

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
  -backend-config="use_lockfile=true" \
  -backend-config="assume_role.role_arn=arn:aws:iam::<account-id>:role/TerraformDeployRole" \
  -backend-config="assume_role.session_name=TerraformBackendSession" \
  -backend-config="profile=$AWS_PROFILE"
terraform plan -out=tfplan \
  -var="terraform_deploy_role_arn=arn:aws:iam::<account-id>:role/TerraformDeployRole"
terraform apply tfplan

# SSM sessions
aws ssm start-session --target <instance-id>

# Docker local dev
docker compose -f docker/docker-compose.yml up -d
```

## Architecture

See [docs/ARCHITECTURE.md](./docs/ARCHITECTURE.md) for full diagrams.
