#!/bin/bash
# Update Route 53 A record for this instance on boot
# Called by systemd service (bounty-dns.service)
set -euo pipefail

# Get metadata (IMDSv2 with fallback)
IMDS_TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" 2>/dev/null || echo "")
if [ -n "$IMDS_TOKEN" ]; then
  INSTANCE_ID=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
  PRIVATE_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/local-ipv4)
else
  INSTANCE_ID=$(curl -s http://169.254.169.254/latest/meta-data/instance-id)
  PRIVATE_IP=$(curl -s http://169.254.169.254/latest/meta-data/local-ipv4)
fi

# Get instance tags to determine role
ROLE=$(aws ec2 describe-tags --filters "Name=resource-id,Values=$INSTANCE_ID" "Name=key,Values=Role" --query "Tags[0].Value" --output text)

if [ -z "$ROLE" ] || [ "$ROLE" == "None" ]; then
  echo "No Role tag found, skipping DNS update"
  exit 0
fi

# Get zone ID from tags
ZONE_ID=$(aws ec2 describe-tags --filters "Name=resource-id,Values=$INSTANCE_ID" "Name=key,Values=Route53ZoneId" --query "Tags[0].Value" --output text)

if [ -z "$ZONE_ID" ] || [ "$ZONE_ID" == "None" ]; then
  ZONE_ID="${route53_zone_id}"
fi

ZONE_NAME=$(aws route53 get-hosted-zone --id "$ZONE_ID" --query "HostedZone.Name" --output text)
FQDN="${ROLE}.${ZONE_NAME}"

aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" --change-batch "{
  \"Changes\": [{
    \"Action\": \"UPSERT\",
    \"ResourceRecordSet\": {
      \"Name\": \"$FQDN\",
      \"Type\": \"A\",
      \"TTL\": 60,
      \"ResourceRecords\": [{\"Value\": \"$PRIVATE_IP\"}]
    }
  }]
}"

echo "DNS updated: $FQDN → $PRIVATE_IP"
