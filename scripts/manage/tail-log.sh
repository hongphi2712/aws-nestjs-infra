#!/bin/bash
# Tail bootstrap log on an EC2 instance via SSM
set -euo pipefail

ROLE="${1:-app}"
PROJECT="${2:-bounty}"
ENV="${3:-prod}"

INSTANCE_ID=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV" "Name=tag:Role,Values=$ROLE" "Name=instance-state-name,Values=running" \
  --query "Reservations[].Instances[].InstanceId" \
  --output text)

if [ -z "$INSTANCE_ID" ]; then
  echo "No running $ROLE instance found"
  exit 1
fi

LOG_FILE="/var/log/bounty-${ROLE}-bootstrap.log"
echo "Tailing $LOG_FILE on $ROLE ($INSTANCE_ID)..."
aws ssm start-session --target "$INSTANCE_ID" \
  --document-name AWS-StartInteractiveCommand \
  --parameters "command=\"tail -f $LOG_FILE\""
