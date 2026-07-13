#!/bin/bash
# Test security group restrictions
set -euo pipefail

echo "=== Security Group Test ==="

# Check SSH is closed (port 22)
echo -n "SSH port 22 check: "
SG_IDS=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=*-app-sg" --query "SecurityGroups[].GroupId" --output text)
for SG in $SG_IDS; do
  SSH_RULES=$(aws ec2 describe-security-groups --group-ids "$SG" --query "SecurityGroups[].IpPermissions[?FromPort==\`22\`]" --output text)
  if [ -z "$SSH_RULES" ]; then
    echo "CLOSED (SSM only) ✓"
  else
    echo "OPEN (check if intentional)"
  fi
done

# Check HTTPS is open
echo -n "HTTPS port 443: "
SG_IDS=$(aws ec2 describe-security-groups --filters "Name=group-name,Values=*-app-sg" --query "SecurityGroups[].GroupId" --output text)
for SG in $SG_IDS; do
  HTTPS_RULES=$(aws ec2 describe-security-groups --group-ids "$SG" --query "SecurityGroups[].IpPermissions[?FromPort==\`443\`]" --output text)
  if [ -n "$HTTPS_RULES" ]; then
    echo "OPEN ✓"
  else
    echo "MISSING ✗"
    exit 1
  fi
done

echo "=== Security group tests passed ==="
