#!/bin/bash
# Stop all 3 EC2 instances by tag
set -euo pipefail

PROJECT="${1:-bounty}"
ENV="${2:-prod}"

INSTANCES=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV" "Name=instance-state-name,Values=running" \
  --query "Reservations[].Instances[].InstanceId" \
  --output text)

if [ -z "$INSTANCES" ]; then
  echo "No running instances found for $PROJECT/$ENV"
  exit 0
fi

echo "Stopping instances: $INSTANCES"
aws ec2 stop-instances --instance-ids $INSTANCES
echo "Done. Savings: ~$21/mo while stopped."
