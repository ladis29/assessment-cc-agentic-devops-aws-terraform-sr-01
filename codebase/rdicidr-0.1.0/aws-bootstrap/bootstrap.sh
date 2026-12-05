#!/usr/bin/env bash
# One-time AWS setup so GitHub Actions can deploy this app with short-lived
# OIDC credentials (no stored AWS keys). Idempotent: safe to run again.
#
# Creates (or updates):
#   - S3 bucket for Terraform state (versioned, private)
#   - IAM OIDC identity provider for token.actions.githubusercontent.com
#   - IAM role github-actions-<app>-deploy, assumable ONLY from the devel and
#     stage branches of the given repository, with the least-privilege policy
#     in deploy-policy.json
#   - GitHub repository variables AWS_ROLE_ARN, AWS_REGION, TF_STATE_BUCKET
#
# Run with credentials that can manage IAM and S3 (an admin profile), once,
# before the CD pipeline runs:
#   ./bootstrap.sh <owner/repo> [region]
set -euo pipefail

REPO="${1:?usage: $0 <owner/repo> [region]}"
REGION="${2:-us-east-1}"
APP="rdicidr"
# The deploy role must NOT match ${APP}-*: the policy lets the pipeline manage
# ${APP}-* roles, and it must never be able to modify itself.
ROLE_NAME="github-actions-${APP}-deploy"
OIDC_HOST="token.actions.githubusercontent.com"
HERE="$(cd "$(dirname "$0")" && pwd)"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
STATE_BUCKET="${APP}-tfstate-${ACCOUNT_ID}"
OIDC_ARN="arn:aws:iam::${ACCOUNT_ID}:oidc-provider/${OIDC_HOST}"
echo "Account ${ACCOUNT_ID} | region ${REGION} | repo ${REPO}"

# 1. Terraform state bucket ----------------------------------------------------
if aws s3api head-bucket --bucket "$STATE_BUCKET" 2>/dev/null; then
  echo "= state bucket ${STATE_BUCKET} exists"
else
  if [ "$REGION" = "us-east-1" ]; then
    aws s3api create-bucket --bucket "$STATE_BUCKET" --region "$REGION" >/dev/null
  else
    aws s3api create-bucket --bucket "$STATE_BUCKET" --region "$REGION" \
      --create-bucket-configuration LocationConstraint="$REGION" >/dev/null
  fi
  echo "+ state bucket ${STATE_BUCKET} created"
fi
aws s3api put-bucket-versioning --bucket "$STATE_BUCKET" \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "$STATE_BUCKET" \
  --public-access-block-configuration \
  BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true

# 2. GitHub OIDC provider (one per account) ---------------------------------------
if aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" >/dev/null 2>&1; then
  echo "= OIDC provider exists"
else
  aws iam create-open-id-connect-provider \
    --url "https://${OIDC_HOST}" \
    --client-id-list sts.amazonaws.com \
    --thumbprint-list 6938fd4d98bab03faadb97b34396831e3780aea1 >/dev/null
  echo "+ OIDC provider created"
fi

# 3. Deploy role: trust only devel/stage of this repo -----------------------------
# Both subject formats are allowed: the branch ref (plain jobs) and the
# GitHub environment (jobs that declare environment: devel|stage).
# New repositories use immutable OIDC subjects that embed the owner and repo
# IDs (repo:owner@123/name@456:...), so read the repo's real prefix from
# GitHub instead of assuming repo:owner/name. A recreated repo gets a new ID:
# run this script again after creating it.
SUB_CFG="$(gh api "repos/${REPO}/actions/oidc/customization/sub")"
if [ "$(echo "$SUB_CFG" | jq -r '.use_default')" != "true" ]; then
  echo "! ${REPO} uses a custom OIDC subject template; this script only supports the default" >&2
  exit 1
fi
SUB_PREFIX="$(echo "$SUB_CFG" | jq -r --arg r "repo:${REPO}" '.sub_claim_prefix // $r')"
echo "OIDC subject prefix: ${SUB_PREFIX}"
TRUST="$(jq -n --arg oidc "$OIDC_ARN" --arg host "$OIDC_HOST" --arg repo "$SUB_PREFIX" '{
  Version: "2012-10-17",
  Statement: [{
    Effect: "Allow",
    Principal: { Federated: $oidc },
    Action: "sts:AssumeRoleWithWebIdentity",
    Condition: {
      StringEquals: { ($host + ":aud"): "sts.amazonaws.com" },
      StringLike: { ($host + ":sub"): [
        "\($repo):ref:refs/heads/devel",
        "\($repo):ref:refs/heads/stage",
        "\($repo):environment:devel",
        "\($repo):environment:stage"
      ] }
    }
  }]
}')"

if aws iam get-role --role-name "$ROLE_NAME" >/dev/null 2>&1; then
  aws iam update-assume-role-policy --role-name "$ROLE_NAME" --policy-document "$TRUST"
  echo "= role ${ROLE_NAME} exists (trust policy refreshed)"
else
  aws iam create-role --role-name "$ROLE_NAME" \
    --description "GitHub Actions CD for ${REPO} (devel/stage only)" \
    --max-session-duration 3600 \
    --assume-role-policy-document "$TRUST" >/dev/null
  echo "+ role ${ROLE_NAME} created"
fi

# 4. Least-privilege permissions ----------------------------------------------------
# shellcheck disable=SC2016  # single quotes on purpose: envsubst gets the variable NAMES
POLICY="$(ACCOUNT_ID="$ACCOUNT_ID" REGION="$REGION" APP="$APP" STATE_BUCKET="$STATE_BUCKET" \
  envsubst '${ACCOUNT_ID} ${REGION} ${APP} ${STATE_BUCKET}' < "${HERE}/deploy-policy.json")"
echo "$POLICY" | jq empty
aws iam put-role-policy --role-name "$ROLE_NAME" \
  --policy-name "${APP}-deploy" --policy-document "$POLICY"
echo "= inline policy ${APP}-deploy applied"

# 5. Hand the values to the pipeline (not secrets: no credentials involved) -----
ROLE_ARN="arn:aws:iam::${ACCOUNT_ID}:role/${ROLE_NAME}"
gh variable set AWS_ROLE_ARN    --repo "$REPO" --body "$ROLE_ARN"
gh variable set AWS_REGION      --repo "$REPO" --body "$REGION"
gh variable set TF_STATE_BUCKET --repo "$REPO" --body "$STATE_BUCKET"

echo
echo "Done. Role: ${ROLE_ARN}"
echo "State:  s3://${STATE_BUCKET}/${APP}/<env>/terraform.tfstate"
