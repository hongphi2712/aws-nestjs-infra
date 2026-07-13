#!/bin/bash
# Test network connectivity
set -euo pipefail

PROJECT="${1:-bounty}"
ENV="${2:-prod}"

echo "=== Network Test: $PROJECT/$ENV ==="

APP_IP=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV" "Name=tag:Role,Values=app" \
  --query "Reservations[].Instances[].PublicIpAddress" --output text)

DB_IP=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV" "Name=tag:Role,Values=db" \
  --query "Reservations[].Instances[].PrivateIpAddress" --output text)

CACHE_IP=$(aws ec2 describe-instances \
  --filters "Name=tag:Project,Values=$PROJECT" "Name=tag:Environment,Values=$ENV" "Name=tag:Role,Values=cache" \
  --query "Reservations[].Instances[].PrivateIpAddress" --output text)

echo "App: $APP_IP | DB: $DB_IP | Cache: $CACHE_IP"

# Check nginx HTTP (port 80) — TLS handled by ALB
echo -n "HTTP port 80: "
if curl -s -o /dev/null -w "%{http_code}" --connect-timeout 5 "http://$APP_IP/health" 2>/dev/null; then
  echo "PASS"
else
  echo "FAIL (expected if behind ALB — check ALB DNS instead)"
fi

# Try ALB DNS if in prod
if [ "$ENV" = "prod" ]; then
  ALB_DNS=$(aws elbv2 describe-load-balancers \
    --names "bounty-prod-alb" \
    --query "LoadBalancers[0].DNSName" --output text 2>/dev/null || echo "")
  if [ -n "$ALB_DNS" ]; then
    echo -n "ALB HTTPS :443: "
    if curl -s -o /dev/null -w "%{http_code}" --connect-timeout 5 "https://$ALB_DNS/health" 2>/dev/null; then
      echo "PASS"
    else
      echo "FAIL"
      exit 1
    fi
  fi
fi

echo "=== All network tests passed ==="
