#!/usr/bin/env bash
# 共用設定：每支 lab 腳本都會 source 這個檔案
set -euo pipefail
[ -f ~/.agentcore-env ] && { set +u; . ~/.agentcore-env; set -u; }
TUTORIAL_DIR="${TUTORIAL_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
LABS="$TUTORIAL_DIR/labs"
PROJECT_PARENT="${PROJECT_PARENT:-${WORK:-$HOME}}"
PROJECT="$PROJECT_PARENT/CustomerSupport"
APP="$PROJECT/app/CustomerSupport"
step() { printf '\n\033[34m==> %s\033[0m\n' "$*"; }
uuid() { python3 -c 'import uuid; print(uuid.uuid4())'; }
ssm()  { aws ssm get-parameter --name "/app/customersupport/agentcore/$1" --query Parameter.Value --output text; }
# 由 lab4-user-token.sh 產生的 Token 檔（操作者本人執行）
TOKEN_FILE="${TOKEN_FILE:-${WORK:-$HOME}/.token}"
token() { [ -s "$TOKEN_FILE" ] || { echo "請先執行 scripts/lab4-user-token.sh 取得 Token" >&2; return 1; }; cat "$TOKEN_FILE"; }
# 工作坊（CLI 1.3.0）的呼叫方式：--runtime 必填、提示詞放在 JSON --payload，
# 回應是 SSE 串流，用 sse.jq 還原成純文字。用法：invoke "問句" [其他 agentcore invoke 參數…]
SSE_JQ="$LABS/lab1/sse.jq"
invoke() {
  local prompt=$1; shift
  agentcore invoke --runtime CustomerSupport \
    --payload "$(jq -nc --arg p "$prompt" '{prompt: $p}')" "$@" --json | jq -r -f "$SSE_JQ"
}
# 以「資源類型 名稱: 狀態」列出部署狀態（agentcore status 不加 --json 會進入互動式瀏覽器）
status() { agentcore status --json | jq -r '.resources[] | "\(.resourceType) \(.name): \(.deploymentState)"'; }
# 把 Lambda 包成 Gateway target 的設定檔。用法：lambda_target <名稱> <Lambda ARN> <schema 路徑>
lambda_target() {
  local f; f=$(mktemp)
  jq -n --arg n "$1" --arg arn "$2" --arg schema "$3" \
    '{name: $n, targetType: "lambdaFunctionArn", lambdaFunctionArn: {lambdaArn: $arn, toolSchemaFile: $schema}}' > "$f"
  echo "$f"
}
get_token() {
  aws cognito-idp initiate-auth --auth-flow USER_PASSWORD_AUTH \
    --client-id "$(ssm web_client_id)" \
    --auth-parameters "USERNAME=workshopuser@example.com,PASSWORD=WorkshopPass1!" \
    --query 'AuthenticationResult.AccessToken' --output text
}
