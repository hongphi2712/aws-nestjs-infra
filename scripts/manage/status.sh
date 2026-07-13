#!/bin/bash
# Show EC2 instance status by tag
set -euo pipefail

PROJECT="${1:-bounty}"
ENV="${2:-prod}"

aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV" \
  --query "Reservations[].Instances[].[Tags[?Key=='Name'].Value|[0],InstanceId,State.Name,PublicIpAddress,PrivateIpAddress,InstanceType]" \
  --output table
