#!/bin/bash
set -euo pipefail

readonly LOGFILE="/var/log/bounty-db-bootstrap.log"
exec > >(tee -a "$LOGFILE") 2>&1

echo "=== DB bootstrap started: $(date) ==="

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

# docker-compose file for DB services
cat > /opt/docker-compose-db.yml << 'COMPOSE'
services:
  postgres:
    image: postgres:16-alpine
    container_name: bounty-postgres
    restart: unless-stopped
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: api
    ports:
      - "5432:5432"
    volumes:
      - postgres_data:/var/lib/postgresql/data
    healthcheck:
      test: ["CMD-SHELL", "pg_isready -U postgres"]
      interval: 5s
      timeout: 5s
      retries: 5
  mongo:
    image: mongo:7
    container_name: bounty-mongo
    restart: unless-stopped
    environment:
      MONGO_INITDB_ROOT_USERNAME: root
      MONGO_INITDB_ROOT_PASSWORD: root
      MONGO_INITDB_DATABASE: bounty
    ports:
      - "27017:27017"
    volumes:
      - mongo_data:/data/db
    healthcheck:
      test: ["CMD", "mongosh", "--quiet", "--eval", "db.adminCommand('ping').ok"]
      interval: 5s
      timeout: 5s
      retries: 5
volumes:
  postgres_data:
  mongo_data:
COMPOSE

docker compose -f /opt/docker-compose-db.yml pull
docker compose -f /opt/docker-compose-db.yml up -d

# Wait for Postgres
for i in {1..30}; do
  if docker exec bounty-postgres pg_isready -U postgres >/dev/null 2>&1; then
    echo "Postgres is ready"; break
  fi
  sleep 2
done

# Fetch secrets and create DB users
SECRET_JSON=$(aws secretsmanager get-secret-value --secret-id ${app_config_secret_name} --region ${region} --query SecretString --output text)
DB_PASSWORD=$(echo "$SECRET_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['db_password'])")
DB_MIGRATOR_PASSWORD=$(echo "$SECRET_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['db_migrator_password'])")

docker exec -i bounty-postgres psql -U postgres <<SQL
CREATE USER app_user WITH PASSWORD '$${DB_PASSWORD}' CREATEDB;
CREATE USER migrator WITH PASSWORD '$${DB_MIGRATOR_PASSWORD}' CREATEDB;
GRANT ALL PRIVILEGES ON DATABASE api TO app_user;
GRANT ALL PRIVILEGES ON DATABASE api TO migrator;
SQL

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

echo "=== DB bootstrap complete: $(date) ==="
