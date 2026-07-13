#!/bin/bash
# Start all 3 EC2 instances by tag
set -euo pipefail

PROJECT="${1:-bounty}"
ENV="${2:-prod}"

INSTANCES=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV" "Name=instance-state-name,Values=stopped" \
  --query "Reservations[].Instances[].InstanceId" \
  --output text)

if [ -z "$INSTANCES" ]; then
  echo "No stopped instances found for $PROJECT/$ENV"
  exit 0
fi

echo "Starting instances: $INSTANCES"
aws ec2 start-instances --instance-ids $INSTANCES
echo "Done. Wait ~2 min for services to become ready."
