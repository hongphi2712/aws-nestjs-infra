#!/bin/bash
# Test Route53 private DNS resolution
set -euo pipefail

echo "=== DNS Test ==="

# Get zone info
ZONE_ID=$(aws route53 list-hosted-zones --query "HostedZones[?Config.PrivateZone==\`true\`].Id" --output text | head -1)
ZONE_NAME=$(aws route53 get-hosted-zone --id "$ZONE_ID" --query "HostedZone.Name" --output text)

echo "Zone: $ZONE_NAME ($ZONE_ID)"

# Test records exist
for RECORD in db cache app; do
  echo -n "$RECORD.$ZONE_NAME: "
  RECORD_VALUE=$(aws route53 list-resource-record-sets --hosted-zone-id "$ZONE_ID" --query "ResourceRecordSets[?Name==\`${RECORD}.${ZONE_NAME}\`].ResourceRecords[0].Value" --output text)
  if [ -n "$RECORD_VALUE" ] && [ "$RECORD_VALUE" != "None" ]; then
    echo "$RECORD_VALUE ✓"
  else
    echo "MISSING ✗"
    exit 1
  fi
done

echo "=== DNS tests passed ==="
