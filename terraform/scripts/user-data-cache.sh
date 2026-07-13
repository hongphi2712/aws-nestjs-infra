#!/bin/bash
set -euo pipefail

readonly LOGFILE="/var/log/bounty-cache-bootstrap.log"
exec > >(tee -a "$LOGFILE") 2>&1

echo "=== Cache bootstrap started: $(date) ==="

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y
apt-get install -y ca-certificates curl unzip

cd /tmp
ARCH="$(uname -m)"
[ "$ARCH" = "aarch64" ] && ARCH="arm64" || ARCH="x86_64"
curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$${ARCH}.zip" -o awscliv2.zip
unzip -q awscliv2.zip
./aws/install
rm -rf aws awscliv2.zip
aws --version

# Docker
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/ubuntu/gpg | gpg --dearmor -o /etc/apt/keyrings/docker.gpg
echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.gpg] https://download.docker.com/linux/ubuntu $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null
apt-get update -y
apt-get install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
systemctl enable --now docker

# docker-compose file for Cache services
cat > /opt/docker-compose-cache.yml << 'COMPOSE'
services:
  redis:
    image: redis:7-alpine
    container_name: bounty-redis
    restart: unless-stopped
    ports:
      - "6379:6379"
    volumes:
      - redis_data:/data
    command: redis-server --appendonly yes
    healthcheck:
      test: ["CMD", "redis-cli", "ping"]
      interval: 5s
      timeout: 5s
      retries: 5
  rabbitmq:
    image: rabbitmq:3-management-alpine
    container_name: bounty-rabbitmq
    restart: unless-stopped
    environment:
      RABBITMQ_DEFAULT_USER: guest
      RABBITMQ_DEFAULT_PASS: guest
    ports:
      - "5672:5672"
      - "15672:15672"
    volumes:
      - rabbitmq_data:/var/lib/rabbitmq
    healthcheck:
      test: ["CMD", "rabbitmq-diagnostics", "ping"]
      interval: 5s
      timeout: 5s
      retries: 5
  mailhog:
    image: mailhog/mailhog:latest
    container_name: bounty-mailhog
    restart: unless-stopped
    ports:
      - "1025:1025"
      - "8025:8025"
    healthcheck:
      test: ["CMD", "wget", "--spider", "-q", "http://localhost:8025"]
      interval: 5s
      timeout: 5s
      retries: 5
volumes:
  redis_data:
  rabbitmq_data:
COMPOSE

docker compose -f /opt/docker-compose-cache.yml pull
docker compose -f /opt/docker-compose-cache.yml up -d

# Install DNS auto-update service
cat > /usr/local/bin/update-dns-record.sh << 'SCRIPT'
#!/bin/bash
set -euo pipefail
IMDS_TOKEN=$(curl -s -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 21600" 2>/dev/null || echo "")
if [ -n "$IMDS_TOKEN" ]; then
  INSTANCE_ID=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/instance-id)
  PRIVATE_IP=$(curl -s -H "X-aws-ec2-metadata-token: $IMDS_TOKEN" http://169.254.169.254/latest/meta-data/local-ipv4)
else
  INSTANCE_ID=$(curl -s http://169.254.169.254/latest/meta-data/instance-id)
  PRIVATE_IP=$(curl -s http://169.254.169.254/latest/meta-data/local-ipv4)
fi
ROLE=$(aws ec2 describe-tags --filters "Name=resource-id,Values=$INSTANCE_ID" "Name=key,Values=Role" --query "Tags[0].Value" --output text)
ZONE_ID=$(aws ec2 describe-tags --filters "Name=resource-id,Values=$INSTANCE_ID" "Name=key,Values=Route53ZoneId" --query "Tags[0].Value" --output text 2>/dev/null || echo "${route53_zone_id}")
ZONE_NAME=$(aws route53 get-hosted-zone --id "$ZONE_ID" --query "HostedZone.Name" --output text 2>/dev/null || echo "")
if [ -n "$ZONE_NAME" ]; then
  FQDN="$${ROLE}.$${ZONE_NAME}"
  aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" --change-batch "{\"Changes\":[{\"Action\":\"UPSERT\",\"ResourceRecordSet\":{\"Name\":\"$FQDN\",\"Type\":\"A\",\"TTL\":60,\"ResourceRecords\":[{\"Value\":\"$PRIVATE_IP\"}]}}]}"
  echo "DNS updated: $FQDN → $PRIVATE_IP"
fi
SCRIPT
chmod +x /usr/local/bin/update-dns-record.sh

cat > /etc/systemd/system/bounty-dns.service << 'SERVICE'
[Unit]
Description=Application DNS auto-update (Route 53)
After=network-online.target
Wants=network-online.target
[Service]
Type=oneshot
ExecStart=/usr/local/bin/update-dns-record.sh
User=root
[Install]
WantedBy=multi-user.target
SERVICE

systemctl daemon-reload
systemctl enable bounty-dns.service
systemctl start bounty-dns.service

echo "=== Cache bootstrap complete: $(date) ==="
