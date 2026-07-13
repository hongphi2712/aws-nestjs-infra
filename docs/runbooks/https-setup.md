# HTTPS Setup Runbook

## Overview

HTTPS is handled by **AWS ACM (Certificate Manager)** on the **Application Load Balancer**.
No certificate management is needed on the EC2 instances themselves.

## Adding a New Domain

### 1. Request ACM Certificate

```bash
aws acm request-certificate \
  --domain-name bounty.example.com \
  --validation-method DNS \
  --region ap-southeast-1
```

### 2. Validate via DNS

Get the CNAME validation record:

```bash
aws acm describe-certificate \
  --certificate-arn arn:aws:acm:ap-southeast-1:470226123486:certificate/xxx \
  --query "Certificate.DomainValidationOptions[0].ResourceRecord"
```

Add the CNAME record to your DNS provider (zonedns.vn, Route53, etc.).

### 3. Deploy Terraform

```bash
export TF_VAR_certificate_arn="arn:aws:acm:ap-southeast-1:470226123486:certificate/xxx"
cd terraform/prod && terraform apply
```

## ACM Auto-Renewal

AWS ACM automatically renews certificates issued by it.
No action needed. Check expiry:

```bash
aws acm list-certificates \
  --query "CertificateSummaryList[?DomainName=='bounty.example.com']"
```

## Importing an Existing Certificate

If you have an existing cert (e.g., from Let's Encrypt):

```bash
aws acm import-certificate \
  --certificate fileb://cert.pem \
  --private-key fileb://privkey.pem \
  --certificate-chain fileb://chain.pem
```

## Troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| ALB shows 502 | Target unhealthy | Check app EC2 status: `aws ssm start-session --target <id>` → `systemctl status bounty-api` |
| Certificate "pending validation" | DNS record missing | Add CNAME validation record to DNS |
| HTTPS not working | ALB listener missing cert | Verify `certificate_arn` is set in terraform.tfvars |
| Browser warning "self-signed" | Using wrong cert | Ensure ACM cert is issued by AWS, not self-signed |
