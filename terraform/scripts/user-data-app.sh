#!/bin/bash
set -euo pipefail

readonly LOGFILE="/var/log/bounty-app-bootstrap.log"
exec > >(tee -a "$LOGFILE") 2>&1

echo "=== App bootstrap started: $(date) ==="

export DEBIAN_FRONTEND=noninteractive
apt-get update -y
apt-get upgrade -y
apt-get install -y ca-certificates curl unzip gnupg git nginx jq netcat-openbsd python3

cd /tmp
ARCH="$(uname -m)"
[ "$ARCH" = "aarch64" ] && ARCH="arm64" || ARCH="x86_64"
curl -fsSL "https://awscli.amazonaws.com/awscli-exe-linux-$${ARCH}.zip" -o awscliv2.zip
unzip -q awscliv2.zip
./aws/install
rm -rf aws awscliv2.zip
aws --version

curl -fsSL https://deb.nodesource.com/setup_20.x | bash -
apt-get install -y nodejs

# Bring up a stable health endpoint before the slower app bootstrap steps.
cat > /etc/nginx/sites-available/bounty.conf << 'NGINX'
server {
    listen 80;
    server_name _;
    client_max_body_size 50m;

    location = /health {
        access_log off;
        return 200 "ok\n";
    }

    location / {
        proxy_pass http://127.0.0.1:3001;
        proxy_http_version 1.1;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        proxy_set_header X-Forwarded-Port $http_x_forwarded_port;
    }
}
NGINX

ln -sf /etc/nginx/sites-available/bounty.conf /etc/nginx/sites-enabled/
rm -f /etc/nginx/sites-enabled/default
nginx -t
systemctl enable --now nginx

echo "Waiting for db + cache..."
for i in {1..60}; do
  if nc -z ${db_host} 5432 && nc -z ${cache_host} 6379; then
    echo "db + cache ready"; break
  fi
  sleep 5
done

# Secrets from SM at runtime
SECRET_JSON=$(aws secretsmanager get-secret-value --secret-id ${app_config_secret_name} --region ${region} --query SecretString --output text)
JWT_SECRET=$(echo "$SECRET_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['jwt_secret'])")
DB_PASSWORD=$(echo "$SECRET_JSON" | python3 -c "import sys,json; print(json.load(sys.stdin)['db_password'])")

# Clone nestjs-boilerplate
git clone "${boilerplate_repo_url}" /opt/app
cd /opt/app

# Generate .env from boilerplate env template + SM secrets
cp env-example-relational .env
sed -i "s|^APP_PORT=.*|APP_PORT=3001|" .env
sed -i "s|^DATABASE_HOST=.*|DATABASE_HOST=${db_host}|" .env
sed -i "s|^DATABASE_USERNAME=.*|DATABASE_USERNAME=app_user|" .env
sed -i "s|^DATABASE_PASSWORD=.*|DATABASE_PASSWORD=$${DB_PASSWORD}|" .env
sed -i "s|^DATABASE_NAME=.*|DATABASE_NAME=api|" .env
sed -i "s|^DATABASE_URL=.*|DATABASE_URL=|" .env
sed -i "s|^AUTH_JWT_SECRET=.*|AUTH_JWT_SECRET=$${JWT_SECRET}|" .env
sed -i "s|^AUTH_REFRESH_SECRET=.*|AUTH_REFRESH_SECRET=$${JWT_SECRET}|" .env
sed -i "s|^AUTH_FORGOT_SECRET=.*|AUTH_FORGOT_SECRET=$${JWT_SECRET}|" .env
sed -i "s|^AUTH_CONFIRM_EMAIL_SECRET=.*|AUTH_CONFIRM_EMAIL_SECRET=$${JWT_SECRET}|" .env
sed -i "s|^MAIL_HOST=.*|MAIL_HOST=${cache_host}|" .env
sed -i "s|^WORKER_HOST=.*|WORKER_HOST=redis://${cache_host}:6379/1|" .env
sed -i "s|^FRONTEND_DOMAIN=.*|FRONTEND_DOMAIN=${web_origin}|" .env
sed -i "s|^BACKEND_DOMAIN=.*|BACKEND_DOMAIN=http://localhost:3001|" .env

# S3 file upload (dùng S3 bucket từ infra)
sed -i "s|^FILE_DRIVER=.*|FILE_DRIVER=s3|" .env
sed -i "s|^AWS_S3_REGION=.*|AWS_S3_REGION=${region}|" .env
sed -i "s|^AWS_DEFAULT_S3_BUCKET=.*|AWS_DEFAULT_S3_BUCKET=${s3_bucket_name}|" .env

npm install
npm run build

# TypeORM migrations + seed
npm run migration:run
npm run seed:run:relational

# systemd service for NestJS API (npm run start:prod)
cat > /etc/systemd/system/bounty-api.service << 'SERVICE'
[Unit]
Description=NestJS Boilerplate API
After=network-online.target nginx.service
Wants=network-online.target
[Service]
Type=simple
User=root
WorkingDirectory=/opt/app
ExecStart=/usr/bin/npm run start:prod
Restart=always
RestartSec=10
StandardOutput=append:/var/log/bounty-app-api.log
StandardError=append:/var/log/bounty-app-api.log
[Install]
WantedBy=multi-user.target
SERVICE

systemctl daemon-reload
systemctl enable bounty-api.service
systemctl start bounty-api.service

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

echo "=== App bootstrap complete: $(date) ==="
