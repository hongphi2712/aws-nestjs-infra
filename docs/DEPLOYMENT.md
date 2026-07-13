# Deployment Guide

## Prerequisites

- AWS Account with appropriate permissions
- Terraform >= 1.10.0
- AWS CLI configured
- Domain name (optional, for HTTPS)
- GitHub Personal Access Token (for private repo clone)

## Step 1: IAM Setup (1 lần duy nhất)

```bash
# Login as root để tạo IAM resources
aws login

# Chạy setup script
bash scripts/setup/setup-iam-terraform-deployer.sh

# Script tạo:
#   1. IAM user terraform-deployer (access key, CLI only)
#   2. IAM role TerraformDeployRole (scoped policy, không AdminAccess)
#   3. MFA enforcement (bắt buộc khi assume role)

# Sau khi có access key, logout root
# Từ nay chỉ dùng profile terraform-deployer
export AWS_PROFILE=terraform-deployer
```

> **Security**: `TerraformDeployRole` phải tồn tại trước khi chạy Terraform. S3 backend và provider đều assume role này; profile/user gốc chỉ cần quyền `sts:AssumeRole` kèm MFA.

## Step 2: Bootstrap State Backend

```bash
export AWS_PROFILE=terraform-deployer

# Create S3 bucket for Terraform state
aws s3 mb s3://bounty-tf-state-<your-name> --region us-east-1
aws s3api put-bucket-versioning \
  --bucket bounty-tf-state-<your-name> \
  --versioning-configuration Status=Enabled
aws s3api put-bucket-encryption \
  --bucket bounty-tf-state-<your-name> \
  --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSE":"AES256"}}]}'

# Terraform S3 backend uses native lockfile:
#   terraform init -backend-config="use_lockfile=true"
```

> **Note**: Các lệnh trên cần S3 permissions. Nếu user `terraform-deployer` chưa có quyền tạo/cấu hình bucket, tạm thời dùng root session cho bước này, hoặc dùng AWS Console.

## Step 3: Create Secrets

```bash
# Generate keys
export MASTER_KEY=$(openssl rand -base64 32)
export JWT_SECRET=$(openssl rand -base64 64)
export DB_PASSWORD=$(openssl rand -base64 16)
export DB_MIGRATOR_PASSWORD=$(openssl rand -base64 16)

# Store in AWS Secrets Manager
aws secretsmanager create-secret \
  --name bounty/app-config \
  --secret-string "{
    \"master_key\": \"$MASTER_KEY\",
    \"jwt_secret\": \"$JWT_SECRET\",
    \"db_password\": \"$DB_PASSWORD\",
    \"db_migrator_password\": \"$DB_MIGRATOR_PASSWORD\"
  }"

# GitHub PAT (optional, for private repo clone)
aws secretsmanager create-secret \
  --name bounty/github-pat \
  --secret-string "<your-github-personal-access-token>"
```

## Step 4: Generate SSH Key Pair

```bash
ssh-keygen -t ed25519 -f ~/.ssh/bounty-key -C "bounty-deploy"
```

## Step 5: Configure Terraform

```bash
cd terraform/prod
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars:
#   - Set github_repo_url
#   - Set certbot_domain and certbot_email (optional)
#   - Adjust instance types if needed
```

## Step 6: Deploy

```bash
export AWS_PROFILE=terraform-deployer

cd terraform/prod

# Initialize (one time)
terraform init \
  -backend-config="bucket=bounty-tf-state-<your-name>" \
  -backend-config="key=bounty-infra/prod.tfstate" \
  -backend-config="region=ap-southeast-1" \
  -backend-config="use_lockfile=true" \
  -backend-config="assume_role.role_arn=arn:aws:iam::<account-id>:role/TerraformDeployRole" \
  -backend-config="assume_role.session_name=TerraformBackendSession"

# Plan
terraform plan -out=tfplan \
  -var="terraform_deploy_role_arn=arn:aws:iam::<account-id>:role/TerraformDeployRole"

# Apply
terraform apply tfplan
```

> Nếu `TerraformDeployRole` chưa tồn tại, chạy `scripts/setup/setup-iam-terraform-deployer.sh` bằng root/admin session trước. Đừng dùng long-lived admin credentials cho workflow bình thường.

## Step 7: Verify

```bash
# Check IAM role being used (should show temporary credentials)
aws sts get-caller-identity --profile terraform-deployer
# → Arn: arn:aws:iam::470226123486:user/terraform-deployer

# Check instance status
aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=bounty" "Name=tag:Environment,Values=prod" \
  --query "Reservations[].Instances[].[Tags[?Key=='Name'].Value|[0],State.Name,PublicIpAddress]" \
  --output table

# SSM into app instance
aws ssm start-session --target <app-instance-id>

# Check bootstrap logs
sudo tail -f /var/log/bounty-app-bootstrap.log
```

## Destroy

```bash
cd terraform/prod
terraform destroy -auto-approve
```

> **Warning**: Destroying db/cache instances will LOSE ALL DATA. EBS volumes have `delete_on_termination = true`. Ensure you have snapshots before destroying.

## Related

- [Architecture](./ARCHITECTURE.md)
- [HTTPS Setup](./runbooks/https-setup.md)
- [Certificate Rotation](./runbooks/rotate-tls-cert.md)
- [Restore from Snapshot](./runbooks/restore-from-snapshot.md)
