#!/usr/bin/env bash
# 清理（第二部分）：99-cleanup.sh 之後仍會留下、但可能持續計費或占空間的帳號層級項目
#   1. CDKToolkit 的資產 S3 桶：CDK 以 Retain 保留，刪除 CDKToolkit 堆疊後仍在
#   2. 工作坊產生的 CloudWatch 日誌群組（日誌儲存會計費）
#   3.（選用）把 Transaction Search 還原為 X-Ray 預設，並刪除前置步驟加的日誌資源政策
# 只在「這個帳號沒有其他服務在用 CDK / Transaction Search」時執行 1 與 3。
# 用法：
#   ./scripts/99-cleanup-account.sh                          # 1＋2
#   DISABLE_TRANSACTION_SEARCH=true ./scripts/99-cleanup-account.sh   # 1＋2＋3
set -euo pipefail
ACCT=$(aws sts get-caller-identity --query Account --output text)
REGION=${AWS_REGION:-us-east-1}
step() { printf '\n\033[34m==> %s\033[0m\n' "$*"; }

step "1/3 CDK 資產桶"
B="cdk-hnb659fds-assets-${ACCT}-${REGION}"
if aws cloudformation describe-stacks --stack-name CDKToolkit >/dev/null 2>&1; then
  echo "CDKToolkit 堆疊仍存在，表示帳號還在使用 CDK，略過"
elif aws s3api head-bucket --bucket "$B" >/dev/null 2>&1; then
  python3 - "$B" <<'PY'
import boto3, sys
boto3.resource("s3").Bucket(sys.argv[1]).object_versions.delete()
PY
  aws s3api delete-bucket --bucket "$B" && echo "已刪除 $B"
else
  echo "沒有 $B"
fi

step "2/3 工作坊的日誌群組"
for prefix in /aws/bedrock-agentcore/ /aws/lambda/workshop-; do
  for g in $(aws logs describe-log-groups --log-group-name-prefix "$prefix" --query 'logGroups[].logGroupName' --output text); do
    aws logs delete-log-group --log-group-name "$g" && echo "已刪除 $g"
  done
done

step "3/3（選用）Transaction Search"
if [ "${DISABLE_TRANSACTION_SEARCH:-false}" = "true" ]; then
  aws xray update-trace-segment-destination --destination XRay --output text
  aws xray update-indexing-rule --name Default --rule '{"Probabilistic": {"DesiredSamplingPercentage": 1}}' >/dev/null
  aws logs delete-resource-policy --policy-name TransactionSearchXRayAccess 2>/dev/null && echo "已刪除資源政策 TransactionSearchXRayAccess" || true
  for g in aws/spans /aws/application-signals/data; do
    aws logs delete-log-group --log-group-name "$g" 2>/dev/null && echo "已刪除 $g" || true
  done
else
  echo "略過（設定 DISABLE_TRANSACTION_SEARCH=true 才還原）"
fi

step "殘留檢查"
aws s3 ls | grep -E 'cdk-hnb659fds' || echo "S3：沒有 CDK 資產桶"
aws logs describe-log-groups --query 'logGroups[].logGroupName' --output text | tr '\t' '\n' \
  | grep -E 'bedrock-agentcore|workshop-|aws/spans|application-signals' || echo "日誌：沒有工作坊的日誌群組"
aws xray get-trace-segment-destination --output text
