#!/bin/bash
# Initialize local dev database
set -euo pipefail

echo "Checking Docker..."
docker info > /dev/null 2>&1 || { echo "Docker not running"; exit 1; }

echo "Starting infrastructure..."
docker compose -f docker/docker-compose.yml up -d postgres mongo redis minio

echo "Waiting for Postgres..."
for i in {1..30}; do
  if docker exec bounty-postgres pg_isready -U postgres >/dev/null 2>&1; then
    break
  fi
  sleep 2
done

echo "Running migrations..."
cd ../app
pnpm db:migrate:deploy
pnpm db:seed

echo "Database initialized successfully."
