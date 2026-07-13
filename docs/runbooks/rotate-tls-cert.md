# TLS Certificate Rotation

## ACM-Managed Certificates

ACM automatically renews certificates **before expiry** (typically at 60 days for a 365-day cert).
**No action required.**

```bash
# Check expiry
aws acm list-certificates \
  --query "CertificateSummaryList[?contains(DomainName, 'bounty')].[DomainName,NotAfter]"
```

## Force Re-issue

If you need to replace a certificate (e.g., compromised key):

```bash
# 1. Request new cert
aws acm request-certificate \
  --domain-name bounty.example.com \
  --validation-method DNS

# 2. Validate DNS (add CNAME to provider)

# 3. Update Terraform with new ARN
export TF_VAR_certificate_arn="arn:aws:acm:...:certificate/new-id"

# 4. Apply
cd terraform/prod && terraform apply

# 5. Delete old cert
aws acm delete-certificate --certificate-arn "arn:aws:acm:...:certificate/old-id"
```

## Imported Certificate Rotation

For imported (non-ACM-issued) certs:

```bash
# 1. Get new cert from your CA
# 2. Import
aws acm import-certificate \
  --certificate-arn "arn:aws:acm:...:certificate/xxx" \
  --certificate fileb://new-cert.pem \
  --private-key fileb://new-privkey.pem \
  --certificate-chain fileb://new-chain.pem

# 3. ALB picks up the new cert automatically (same ARN)
```
