# Architecture

## Deployment Diagram

```mermaid
flowchart TB
    subgraph Internet["🌐 Internet"]
        User["User / Browser<br/>https://bounty.example.com"]
    end

    subgraph AWS["☁️ AWS ap-southeast-1"]
        subgraph Route53["Route 53 — DNS resolution"]
            DNS["bounty.example.com<br/>Alias A record → ALB DNS name"]
        end

        subgraph Cert["ACM Certificate"]
            ACM["TLS cert (auto-renew)"]
        end

        subgraph VPC["VPC 10.0.0.0/16"]
            IGW["Internet Gateway"]

            subgraph PublicSubnets["Public Subnets"]
                ALB["Application Load Balancer<br/>Listener: HTTPS :443<br/>→ TG :80 (HTTP)"]
                EC2DB["EC2 #1: db<br/>t2.micro<br/>Docker: Postgres 16 + Mongo 7"]
                EC2Cache["EC2 #2: cache<br/>t2.micro<br/>Docker: Redis 7 + RabbitMQ + MailHog"]
            end

            subgraph AppLayer["App EC2 (Public Subnet)"]
                nginx["nginx :80<br/>┌──────────────────┐<br/>│ /api/* → proxy   │<br/>│   http://127.0.0.1│<br/>│   :3000 (NestJS) │<br/>│                  │<br/>│ /* → static files│<br/>│   /dist (Vite)   │<br/>└──────────────────┘"]
            end
        end

        subgraph Services["AWS Services"]
            S3[("S3 PoC Bucket")]
            SM[("Secrets Manager")]
            TF_STATE[("Encrypted TF State")]
        end

        DLM[("DLM Daily Snapshots")]
        Lambda["Lambda: auto-stop"]
        CW["CloudWatch Alarms"]
    end

    User -->|"HTTPS :443"| ALB
    DNS -.->|"resolves to ALB DNS"| ALB
    ACM -.->|"TLS termination"| ALB
    ALB -->|"HTTP :80 (TG → SG app only)"| nginx
    nginx -->|"127.0.0.1:3000"| NestJS["NestJS API"]
    nginx -->|"/dist"| Vite["Vite static build"]

    NestJS -->|":5432 db.bounty.internal"| EC2DB
    NestJS -->|":27017 Mongo"| EC2DB
    NestJS -->|":6379 cache.bounty.internal"| EC2Cache
    NestJS -->|"S3 PutObject"| S3
    EC2App -.->|"Secrets at boot"| SM
    EC2DB -.->|"Secrets at boot"| SM
    CW -.->|"CPU < 5% / 2h"| Lambda
    Lambda -.->|"StopInstances"| EC2App[EC2 #3 app]
    Lambda -.->|StopInstances| EC2DB
    Lambda -.->|StopInstances| EC2Cache
    EC2DB -.-> DLM; EC2Cache -.-> DLM; EC2App -.-> DLM
```

## Bootstrap Sequence

```mermaid
sequenceDiagram
    participant TF as Terraform
    participant EC2 as EC2 Instance
    participant UD as User-data Script

    TF->>EC2: aws_instance create
    EC2->>UD: cloud-init on first boot

    Note over UD: === Common ===
    UD->>UD: apt update/upgrade
    UD->>UD: Install Docker CE
    UD->>UD: systemctl enable docker
    UD->>UD: Install AWS CLI

    alt EC2 #1 (db)
        UD->>UD: docker compose up postgres + mongo
        UD->>UD: Fetch secrets from SM
        UD->>UD: CREATE USER app_user + migrator
    else EC2 #2 (cache)
        UD->>UD: docker compose up redis + rabbitmq + mailhog
    else EC2 #3 (app)
        UD->>UD: Install nginx + Node 20 + pnpm
        UD->>UD: git clone (PAT from SM)
        UD->>UD: Create .env (secrets from SM)
        UD->>UD: pnpm install
        UD->>UD: pnpm db:migrate:deploy
        UD->>UD: pnpm db:seed
        UD->>UD: Configure nginx (HTTP reverse proxy)
        UD->>UD: pnpm dev &
        Note right of UD: TLS termination via ALB + ACM<br/>(out of band, not in user-data)
    end

    UD-->>EC2: ready
```

## Security Architecture

| Layer | Control | Notes |
|-------|---------|-------|
| **Auth (Terraform)** | `terraform-deployer` user → AssumeRole → `TerraformDeployRole` | MFA required, temporary credentials, scoped policy (no AdminAccess) |
| **Auth (EC2)** | 3 IAM roles (app/db/cache), least-privilege | app: S3+SM, db: SM read, cache: EC2 describe only |
| **Network** | VPC + SGs + VPC Flow Logs | Egress unrestricted (needed for bootstrap) |
| **ALB SG** inbound | TCP 443 ← 0.0.0.0/0 (HTTPS). TCP 80 ← 0.0.0.0/0 (redirect) | ✅ |
| **ALB SG** outbound | TCP 80 → App SG | ✅ |
| **App SG** inbound | TCP 80 ← ALB SG only. TCP 3000 ✗, 5173 ✗, 22 ✗ (SSM only) | ✅ ALB terminates TLS, nginx :80 từ ALB. NestJS/internal port ko mở internet |
| **DB SG** inbound | TCP 5432, 27017 ← App SG only | ✅ |
| **Cache SG** inbound | TCP 6379, 5672, 1025, 8025 ← App SG only | ✅ |
| **TLS** | ALB + ACM (AWS managed, auto-renew) | ✅ Browser-trusted, HSTS, nginx không cần cert |
| **NestJS** | Binds 127.0.0.1:3000 | ✅ Chỉ nginx local mới access được |
| **Secrets at plan time** | `data.aws_secretsmanager_secret_version` reads full secret value | ⚠️ Secret enters TF state + plan file. `sensitive` chỉ ẩn CLI output, không xoá khỏi state. Mitigation: S3 SSE + restrict IAM read to state bucket |
| **Secrets at runtime** | EC2 fetches via `awscli secretsmanager get-secret-value` | ✅ Runtime retrieval. Secret values NOT passed through Terraform — chỉ có secret name/ARN trong TF |
| **Secrets on disk** | `.env` file created at boot (user-data) | ⚠️ Plaintext on EC2 filesystem. Mitigation: EBS encrypted + restrict EC2 IAM + xoá .env sau boot |
| **Encryption** | EBS gp3 encrypted (AES256), S3 SSE-S3, HSTS 2yr | KMS not used (cost). S3 state bucket nên upgrade lên SSE-KMS + bucket policy deny not-HTTPS |
| **TF State** | S3 + DynamoDB lock | ✅ SSE encryption, versioning, DynamoDB lock prevent concurrent writes |
| **Backup** | DLM daily snapshots (7 day retention) | RPO=24h, RTO=manual restore |
| **Monitoring** | CloudWatch: status check, CPU > 80%, idle < 5% | Composite alarm → Lambda auto-stop |
| **Auto-stop** | Lambda stops all 3 EC2 when ALL idle (CPU < 5% / 2h) | Saves ~$21/mo |

## Cost Breakdown

| Resource | Spec | Monthly Cost |
|----------|------|-------------|
| EC2 #1 (db) | t2.micro 1GB | $8.47 |
| EC2 #2 (cache) | t2.micro 1GB | $8.47 |
| EC2 #3 (app) | t2.micro 1GB | $8.47 |
| EBS gp3 | 3 × 10GB | $2.40 |
| DLM Snapshots | daily, 7d retention | $5.50 |
| CloudWatch | 9 alarms | $0.50 |
| Data Transfer | ~1GB/day | $1.00 |
| **Total** | | **~$34.80/mo** |
| **With idle auto-stop** | ~16h/day running | **~$13.80/mo** |

## Related

- [Deployment Guide](./DEPLOYMENT.md)
- [Terraform README](../terraform/README.md)
