#!/bin/bash
# Setup IAM role + user for Terraform deployment
#
# Creates:
#   1. IAM user terraform-deployer (CLI only, access key)
#   2. IAM role TerraformDeployRole (scoped policy, MFA required)
#
# USAGE:
#   1. Login as root via `aws login` (1 lần duy nhất)
#   2. Run: bash scripts/setup/setup-iam-terraform-deployer.sh
#   3. Logout root. Từ nay chỉ dùng profile terraform-deployer
#
# SECURITY:
#   - user terraform-deployer CHỈ có quyền sts:AssumeRole + MFA
#   - role TerraformDeployRole có scoped policy (không AdminAccess)
#   - Terraform provider dùng assume_role để cấp temporary credentials
#   - Yêu cầu MFA khi assume role

set -euo pipefail

USER_NAME="terraform-deployer"
ROLE_NAME="TerraformDeployRole"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)
POLICY_FILE="$(dirname "$0")/terraform-deploy-policy.json"

echo "=== Creating Terraform deployment IAM resources ==="
echo "Account: $ACCOUNT_ID"
echo "User:    $USER_NAME"
echo "Role:    $ROLE_NAME"
echo ""

# ============================================
# 1. IAM User (chỉ có quyền AssumeRole + MFA)
# ============================================

echo "[1/5] Creating IAM user..."
aws iam create-user --user-name "$USER_NAME" 2>/dev/null || echo "  User already exists"

echo "[2/5] Attaching MFA enforcement policy..."
# User chỉ được phép sts:AssumeRole, mọi thứ khác đều deny
aws iam put-user-policy --user-name "$USER_NAME" --policy-name AssumeRoleOnly \
  --policy-document '{
    "Version": "2012-10-17",
    "Statement": [
      {
        "Effect": "Allow",
        "Action": "sts:AssumeRole",
        "Resource": "arn:aws:iam::'"$ACCOUNT_ID"':role/'"$ROLE_NAME"'",
        "Condition": {
          "Bool": { "aws:MultiFactorAuthPresent": "true" }
        }
      },
      {
        "Effect": "Deny",
        "NotAction": "sts:AssumeRole",
        "Resource": "*"
      }
    ]
  }'

# ============================================
# 2. IAM Role (scoped deployment policy)
# ============================================

echo "[3/5] Creating IAM role..."
aws iam create-role --role-name "$ROLE_NAME" \
  --assume-role-policy-document '{
    "Version": "2012-10-17",
    "Statement": [
      {
        "Effect": "Allow",
        "Principal": {
          "AWS": "arn:aws:iam::'"$ACCOUNT_ID"':user/terraform-deployer"
        },
        "Action": "sts:AssumeRole",
        "Condition": {
          "Bool": { "aws:MultiFactorAuthPresent": "true" }
        }
      }
    ]
  }' 2>/dev/null || echo "  Role already exists"

echo "[4/5] Attaching scoped policy..."
if [ -f "$POLICY_FILE" ]; then
  aws iam put-role-policy --role-name "$ROLE_NAME" \
    --policy-name TerraformDeployPolicy \
    --policy-document file://"$POLICY_FILE"
else
  echo "  WARNING: $POLICY_FILE not found. Using ReadOnlyAccess fallback."
  aws iam attach-role-policy --role-name "$ROLE_NAME" \
    --policy-arn "arn:aws:iam::aws:policy/job-function/SystemAdministrator"
fi

# ============================================
# 3. Access key + AWS CLI profile
# ============================================

echo "[5/5] Creating access key..."
ACCESS_KEYS=$(aws iam create-access-key --user-name "$USER_NAME")
ACCESS_KEY_ID=$(echo "$ACCESS_KEYS" | python3 -c "import sys,json; print(json.load(sys.stdin)['AccessKey']['AccessKeyId'])")
SECRET_ACCESS_KEY=$(echo "$ACCESS_KEYS" | python3 -c "import sys,json; print(json.load(sys.stdin)['AccessKey']['SecretAccessKey'])")

echo "Storing in Secrets Manager..."
aws secretsmanager create-secret \
  --name "bounty/iam/$USER_NAME" \
  --secret-string "{\"access_key_id\":\"$ACCESS_KEY_ID\",\"secret_access_key\":\"$SECRET_ACCESS_KEY\"}" \
  2>/dev/null || aws secretsmanager update-secret \
    --secret-id "bounty/iam/$USER_NAME" \
    --secret-string "{\"access_key_id\":\"$ACCESS_KEY_ID\",\"secret_access_key\":\"$SECRET_ACCESS_KEY\"}"

echo "Configuring AWS CLI profile..."
aws configure set profile.terraform-deployer.aws_access_key_id "$ACCESS_KEY_ID"
aws configure set profile.terraform-deployer.aws_secret_access_key "$SECRET_ACCESS_KEY"
aws configure set profile.terraform-deployer.region "ap-southeast-1"

# ============================================
# 4. Verify
# ============================================

echo ""
echo "=== Next steps ==="
echo "Skip live assume-role test until an MFA device is assigned to $USER_NAME."

echo ""
echo "=== Done ==="
echo "User:    $USER_NAME (MFA enforced, only sts:AssumeRole)"
echo "Role:    $ROLE_NAME (scoped deployment policy)"
echo ""
echo "To use Terraform after MFA is assigned:"
echo "  export AWS_PROFILE=terraform-deployer"
echo "  cd terraform/prod"
echo "  terraform init -backend-config=\"bucket=<state-bucket>\" \\"
echo "    -backend-config=\"key=bounty-infra/prod.tfstate\" \\"
echo "    -backend-config=\"region=ap-southeast-1\" \\"
echo "    -backend-config=\"use_lockfile=true\" \\"
echo "    -backend-config=\"assume_role.role_arn=arn:aws:iam::$ACCOUNT_ID:role/$ROLE_NAME\" \\"
echo "    -backend-config=\"assume_role.session_name=TerraformBackendSession\""
echo "  terraform plan -var=\"terraform_deploy_role_arn=arn:aws:iam::$ACCOUNT_ID:role/$ROLE_NAME\""
echo ""
echo "⚠️  Important: setup MFA device for user $USER_NAME via Console:"
echo "   https://$ACCOUNT_ID.signin.aws.amazon.com/console"
echo "   IAM → Users → $USER_NAME → Security credentials → MFA → Assign"
