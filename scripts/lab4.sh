#!/usr/bin/env bash
# Lab 4：以 Cognito JWT 保護 Runtime 與 Gateway
source "$(dirname "$0")/lib.sh"
cd "$PROJECT"
# 測試使用者與 Token 由操作者本人以 lab4-user-token.sh 建立（含密碼），本腳本不代為執行
token >/dev/null || exit 1

step "Step 1：確認部署狀態"
status

step "Step 2：Runtime 改用 Cognito JWT"
COGNITO_DISCOVERY_URL=$(ssm cognito_discovery_url)
COGNITO_CLIENT_ID=$(ssm client_id)
COGNITO_WEB_CLIENT_ID=$(ssm web_client_id)
DISC="$COGNITO_DISCOVERY_URL" C1="$COGNITO_CLIENT_ID" C2="$COGNITO_WEB_CLIENT_ID" python3 - <<'PY'
import json, os
p="agentcore/agentcore.json"; c=json.load(open(p))
for r in c["runtimes"]:
    if r["name"]=="CustomerSupport":
        h=r.setdefault("requestHeaderAllowlist",[])
        if "Authorization" not in h: h.append("Authorization")
        r["authorizerType"]="CUSTOM_JWT"
        r["authorizerConfiguration"]={"customJwtAuthorizer":{
            "discoveryUrl":os.environ["DISC"],"allowedClients":[os.environ["C1"],os.environ["C2"]]}}
json.dump(c,open(p,"w"),indent=2)
PY
(cd app/CustomerSupport && uv add pyjwt)
cp "$LABS/lab4/main_runtime_jwt.py" app/CustomerSupport/main.py
agentcore build
agentcore deploy --yes

step "以 Cognito 測試使用者的 Token 呼叫（Token 由 lab4-user-token.sh 產生）"
TOKEN=$(token)
SESSION_3=$(uuid)
invoke "What's the return policy for electronics?" --session-id "$SESSION_3" --bearer-token "$TOKEN"
echo "--- 不帶 Token（應被拒絕）---"
# CLI 會先在本機擋下：Error: CUSTOM_JWT Runtime requires --bearer-token
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "What'"'"'s the return policy for electronics?"}' \
  --session-id "$SESSION_3" --json || true
# 這只證明 CLI 的檢查；直接呼叫 REST API 才能確認是 AWS 端拒絕（預期 HTTP 401/403）
RUNTIME_ARN=$(agentcore status --json | jq -r '.resources[] | select(.resourceType=="runtime" and .name=="CustomerSupport") | .arn')
ENC_ARN=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=''))" "$RUNTIME_ARN")
URL="https://bedrock-agentcore.${AWS_REGION:-us-east-1}.amazonaws.com/runtimes/${ENC_ARN}/invocations?qualifier=DEFAULT"
echo "不帶 Token 的 HTTP 狀態：$(curl -s -o /dev/null -w '%{http_code}' -X POST "$URL" \
  -H 'Content-Type: application/json' -H "X-Amzn-Bedrock-AgentCore-Runtime-Session-Id: $SESSION_3" -d '{"prompt":"hi"}')"
echo "假 Token 的 HTTP 狀態：$(curl -s -o /dev/null -w '%{http_code}' -X POST "$URL" -H 'Authorization: Bearer invalid.token.value' \
  -H 'Content-Type: application/json' -H "X-Amzn-Bedrock-AgentCore-Runtime-Session-Id: $SESSION_3" -d '{"prompt":"hi"}')"

step "Step 3：Gateway 改用 JWT（移除後重建）"
agentcore remove gateway --name my-gateway --yes
agentcore add gateway --name my-gateway-secure --authorizer-type CUSTOM_JWT \
  --authorizer-configuration "$(jq -nc --arg d "$COGNITO_DISCOVERY_URL" --arg c1 "$COGNITO_CLIENT_ID" --arg c2 "$COGNITO_WEB_CLIENT_ID" \
    '{customJwtAuthorizer: {discoveryUrl: $d, allowedClients: [$c1, $c2]}}')"
agentcore add gateway-target --gateway my-gateway-secure \
  --target-configuration "file://$(lambda_target WarrantyCheck "$(ssm warranty_check_lambda_arn)" app/CustomerSupport/tool/warranty_schema.json)"
agentcore add gateway-connector --gateway my-gateway-secure --connector web-search --name WebSearch
cp "$LABS/lab4/client_gateway_jwt.py" app/CustomerSupport/mcp_client/client.py
cp "$LABS/lab4/main_gateway_jwt.py"   app/CustomerSupport/main.py
agentcore build
agentcore deploy --yes
SESSION_E=$(uuid)
echo "--- 經 JWT Gateway 查保固 ---"
invoke "Check the warranty for PROD-001" --session-id "$SESSION_E" --bearer-token "$TOKEN"

step "Step 4：產生測試流量（供 Lab 5 觀測與評估）"
SESSION_D=$(uuid)
for q in "Hi, my name is Sarah and I recently bought a USB-C Hub" \
         "What's the return policy for accessories?" \
         "Tell me about the USB-C Hub" \
         "Check the warranty for PROD-002" \
         "Do you remember my name?"; do
  echo "### $q"
  invoke "$q" --session-id "$SESSION_D" --bearer-token "$TOKEN"
done
