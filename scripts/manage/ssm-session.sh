#!/bin/bash
# Open SSM session to an instance by role name
set -euo pipefail

ROLE="${1:-app}"
PROJECT="${2:-bounty}"
ENV="${3:-prod}"

INSTANCE_ID=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV" "Name=tag:Role,Values=$ROLE" "Name=instance-state-name,Values=running" \
  --query "Reservations[].Instances[].InstanceId" \
  --output text)

if [ -z "$INSTANCE_ID" ]; then
  echo "No running $ROLE instance found for $PROJECT/$ENV"
  exit 1
fi

echo "Connecting to $ROLE ($INSTANCE_ID)..."
aws ssm start-session --target "$INSTANCE_ID"
