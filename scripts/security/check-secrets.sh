#!/bin/bash
# Secrets scanner — prevents accidental credential commits
set -euo pipefail

PATTERNS=(
  'AKIA[0-9A-Z]{16}'                    # AWS Access Key
  '-----BEGIN RSA PRIVATE KEY-----'      # RSA private key
  '-----BEGIN OPENSSH PRIVATE KEY-----'  # OpenSSH private key
  '-----BEGIN PRIVATE KEY-----'          # Generic private key
  'github_pat_[0-9a-zA-Z]{36}'          # GitHub PAT
  'ghp_[0-9a-zA-Z]{36}'                  # GitHub token
  'eyJ[a-zA-Z0-9_-]+\.eyJ[a-zA-Z0-9_-]+' # JWT
  'mongodb://[^:]+:[^@]+@'              # MongoDB connection string
  'postgresql://[^:]+:[^@]+@'           # Postgres connection string
  'master_key'                           # Project-specific
  'jwt_secret'                           # Project-specific
)

SCAN_MODE="${1:-staged}"
EXIT_CODE=0

case "$SCAN_MODE" in
  staged)
    FILES=$(git diff --cached --name-only --diff-filter=ACM)
    ;;
  all)
    FILES=$(git ls-files)
    ;;
  history)
    git log --all --full-history -p | grep -nE "$(IFS='|'; echo "${PATTERNS[*]}")" && exit 1 || exit 0
    ;;
esac

for file in $FILES; do
  if [ ! -f "$file" ]; then continue; fi
  for pattern in "${PATTERNS[@]}"; do
    if grep -qE "$pattern" "$file" 2>/dev/null; then
      echo "⚠️  Possible secret in $file (pattern: $pattern)"
      EXIT_CODE=1
    fi
  done
done

if [ "$EXIT_CODE" -eq 0 ]; then
  echo "✅ No secrets detected"
fi
exit $EXIT_CODE
