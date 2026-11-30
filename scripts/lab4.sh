#!/usr/bin/env bash
# Lab 4：以 Cognito JWT 保護 Runtime 與 Gateway
source "$(dirname "$0")/lib.sh"
cd "$PROJECT"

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

step "建立 Cognito 測試使用者並取得 Token（請操作者本人執行）"
[ -s "$TOKEN_FILE" ] || "$(dirname "$0")/lab4-user-token.sh"
TOKEN=$(token)
SESSION_3=$(uuid)
invoke "What's the return policy for electronics?" --session-id "$SESSION_3" --bearer-token "$TOKEN"
echo "--- 不帶 Token（應被拒絕）---"
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "What'"'"'s the return policy for electronics?"}' \
  --session-id "$SESSION_3" --json || true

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
invoke "Check the warranty for PROD-001" --session-id "$SESSION_E" --bearer-token "$TOKEN"

step "Step 4：產生測試流量（供 Lab 5 觀測與評估）"
SESSION_D=$(uuid)
for q in "Hi, my name is Sarah and I recently bought a USB-C Hub" \
         "What's the return policy for accessories?" \
         "Tell me about the USB-C Hub" \
         "Check the warranty for PROD-002" \
         "Do you remember my name?"; do
  invoke "$q" --session-id "$SESSION_D" --bearer-token "$TOKEN"
done
