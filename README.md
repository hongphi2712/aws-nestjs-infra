# bounty-infra

Infrastructure-as-Code for the **Bounty Bug Bounty Platform** — a HackerOne-like security platform running on AWS.

> **Portfolio project** demonstrating multi-environment Terraform, AWS architecture, Docker orchestration, CI/CD pipelines, and security automation.

---

## Architecture Overview

```
3 × EC2 t2.micro (Ubuntu 24.04) + Route53 + S3 + DLM + CloudWatch
├── EC2 #1 (db)      → Postgres 16 + MongoDB 7
├── EC2 #2 (cache)   → Redis 7 + RabbitMQ + MailHog
└── EC2 #3 (app)     → NestJS API + React Vite + nginx (Let's Encrypt)
```

All 3 EC2 in **public subnets** with **least-privilege Security Groups**.
SSH is **closed** — access via SSM Session Manager only.

---

## Key Features

| Feature | Detail |
|---------|--------|
| **Terraform** | Modular IaC: networking, EC2, IAM, DNS, storage, backup, monitoring, auto-stop |
| **Multi-environment** | `prod` + `staging` with shared modules |
| **AWS Services** | VPC, EC2, S3, Route53, Secrets Manager, IAM, DLM, CloudWatch, Lambda |
| **Security** | SSM-only, IMDSv2, **AssumeRole (no long-lived AdminAccess)**, VPC Flow Logs |
| **IAM** | User `terraform-deployer` (only `sts:AssumeRole` + MFA) → Role `TerraformDeployRole` (scoped policy) |
| **Auto-stop** | Lambda + CloudWatch composite alarm stops idle instances (saves $21/mo) |
| **Backup** | DLM daily snapshots + 7-day retention |
| **CI/CD** | GitHub Actions: `terraform plan` on PR, `terraform apply` on main |
| **Docker** | Local dev environment (Postgres, Mongo, Redis, MinIO, MailHog, RabbitMQ) |

---

## Project Structure

```
bounty-infra/
├── .github/workflows/          # CI/CD pipelines
├── terraform/
│   ├── modules/                # 10 reusable Terraform modules
│   │   ├── networking/         # VPC + subnets + IGW + SGs
│   │   ├── ec2/                # Parameterized EC2 instance
│   │   ├── iam/                # IAM roles for EC2 (app/db/cache)
│   │   ├── ...                 # dns, storage, backup, monitoring, auto-stop, flow-logs, iam-password-policy
│   ├── prod/                   # Production environment
│   ├── staging/                # Staging environment
│   └── scripts/                # User-data bootstrap scripts
├── docker/                     # Docker Compose for local dev
├── lambda/auto-stop/           # Python Lambda function
├── scripts/
│   ├── manage/                 # EC2 management scripts
│   ├── security/               # Secrets scanning
│   ├── db/                     # Database init/reset
│   └── setup/                  # IAM setup (role + user)
├── tests/                      # Infrastructure tests
└── docs/                       # Documentation
```

---

## Auth & IAM Security

```
                    ┌─────────────────────────────┐
                    │ IAM User terraform-deployer  │
                    │ • Access key (long-lived)    │
                    │ • Only sts:AssumeRole        │
                    │ • MFA required               │
                    └──────────┬──────────────────┘
                               │ sts:AssumeRole + MFA
                               ▼
                    ┌─────────────────────────────┐
                    │ IAM Role TerraformDeployRole │
                    │ • Temporary credentials      │
                    │ • Scoped deployment policy   │
                    │ • No AdministratorAccess     │
                    └──────────┬──────────────────┘
                               │
                    ┌──────────▼──────────────────┐
                    │ Terraform provider           │
                    │ (sau khi bootstrap role)     │
                    └─────────────────────────────┘
```

User `terraform-deployer` chỉ cần quyền `sts:AssumeRole` vào `TerraformDeployRole` với MFA. Terraform S3 backend và provider đều assume role này; tạo role trước bằng setup script rồi mới chạy `terraform init/plan`.

---

## Quick Start

### Prerequisites

- AWS account with appropriate permissions
- Terraform >= 1.10
- AWS CLI configured
- Domain (optional, for HTTPS)

### 1. Setup IAM (1 lần, cần root session)

```bash
# Login as root (1 lần duy nhất)
aws login

# Run setup script → tạo user + role + MFA enforcement
bash scripts/setup/setup-iam-terraform-deployer.sh

# Logout root, từ nay chỉ dùng:
export AWS_PROFILE=terraform-deployer
```

### 2. Bootstrap State Backend

```bash
# S3 state bucket with native lockfile
aws s3 mb s3://bounty-tf-state-<your-name> --region us-east-1
aws s3api put-bucket-versioning --bucket bounty-tf-state-<your-name> --versioning-configuration Status=Enabled
# Terraform init will use -backend-config="use_lockfile=true"; no DynamoDB lock table needed.
```

### 3. Create Secrets

```bash
aws secretsmanager create-secret --name bounty-infra/app-config --secret-string '{
  "master_key": "'$(openssl rand -base64 32)'",
  "jwt_secret": "'$(openssl rand -base64 64)'",
  "db_password": "'$(openssl rand -base64 16)'",
  "db_migrator_password": "'$(openssl rand -base64 16)'"
}'
```

### 4. Deploy

```bash
export AWS_PROFILE=terraform-deployer

cd terraform/prod
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your values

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
```

---

## Cost Breakdown

| Resource | Cost/mo |
|----------|---------|
| 3 × t2.micro EC2 | $25.40 |
| 3 × 10GB gp3 EBS | $2.40 |
| DLM Snapshots | $5.50 |
| CloudWatch Alarms | $0.50 |
| VPC Flow Logs | $2.00 |
| Data Transfer | $1.00 |
| Lambda | $0.00 |
| **Total** | **~$36.80/mo** |

*Auto-stop when idle saves ~$21/mo.*

---

## License

MIT
