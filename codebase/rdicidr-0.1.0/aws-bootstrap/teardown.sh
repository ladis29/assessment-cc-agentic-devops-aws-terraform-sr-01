#!/usr/bin/env bash
# Removes what bootstrap.sh created. Run only AFTER `terraform destroy` of
# every environment: the state bucket holds their state.
#   ./teardown.sh <owner/repo> [--keep-oidc]
set -euo pipefail

REPO="${1:?usage: $0 <owner/repo> [--keep-oidc]}"
APP="rdicidr"
ROLE_NAME="github-actions-${APP}-deploy"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
STATE_BUCKET="${APP}-tfstate-${ACCOUNT_ID}"

aws iam delete-role-policy --role-name "$ROLE_NAME" --policy-name "${APP}-deploy" 2>/dev/null || true
aws iam delete-role --role-name "$ROLE_NAME" 2>/dev/null && echo "- role ${ROLE_NAME}" || true

if [ "${2:-}" != "--keep-oidc" ]; then
  aws iam delete-open-id-connect-provider \
    --open-id-connect-provider-arn "arn:aws:iam::${ACCOUNT_ID}:oidc-provider/token.actions.githubusercontent.com" \
    2>/dev/null && echo "- OIDC provider" || true
fi

if aws s3api head-bucket --bucket "$STATE_BUCKET" 2>/dev/null; then
  # Versioned bucket: every object version and delete marker must go first.
  while :; do
    BATCH="$(aws s3api list-object-versions --bucket "$STATE_BUCKET" --max-items 500 --output json \
      --query '{Objects: [Versions[].{Key:Key,VersionId:VersionId}, DeleteMarkers[].{Key:Key,VersionId:VersionId}][] }')"
    [ "$(echo "$BATCH" | jq '.Objects | length')" -eq 0 ] && break
    aws s3api delete-objects --bucket "$STATE_BUCKET" --delete "$BATCH" >/dev/null
  done
  aws s3api delete-bucket --bucket "$STATE_BUCKET" && echo "- bucket ${STATE_BUCKET}"
fi

for v in AWS_ROLE_ARN AWS_REGION TF_STATE_BUCKET; do
  gh variable delete "$v" --repo "$REPO" 2>/dev/null || true
done
echo "Done."
