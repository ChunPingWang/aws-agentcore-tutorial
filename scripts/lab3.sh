#!/usr/bin/env bash
# Lab 3：用 AgentCore Gateway 把既有 Lambda 與受管 Web Search 變成 MCP 工具
source "$(dirname "$0")/lib.sh"
cd "$PROJECT"
USER_HEADER="X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id"

step "Step 1：取得 Lambda ARN"
WARRANTY_LAMBDA_ARN=$(ssm warranty_check_lambda_arn)
echo "Lambda ARN: $WARRANTY_LAMBDA_ARN"

step "Step 2：工具 Schema"
mkdir -p app/CustomerSupport/tool
cp "$LABS/lab3/warranty_schema.json" app/CustomerSupport/tool/warranty_schema.json

step "Step 3：新增 Gateway、Lambda Target 與 Web Search Connector"
# 這個 Gateway 還沒有驗證（Lab 4 會以 JWT 重建），不要長時間留著
agentcore add gateway --name my-gateway
agentcore add gateway-target --gateway my-gateway \
  --target-configuration "file://$(lambda_target WarrantyCheck "$WARRANTY_LAMBDA_ARN" app/CustomerSupport/tool/warranty_schema.json)"
agentcore add gateway-connector --gateway my-gateway --connector web-search --name WebSearch

step "Step 4：MCP Client 與 main.py"
mkdir -p app/CustomerSupport/mcp_client
touch app/CustomerSupport/mcp_client/__init__.py
(cd app/CustomerSupport && uv add "mcp ~= 1.24.0")
cp "$LABS/lab3/client.py" app/CustomerSupport/mcp_client/client.py
cp "$LABS/lab3/main.py"   app/CustomerSupport/main.py

step "Step 5：部署"
agentcore deploy --yes

step "Step 6：測試 Gateway 工具"
SESSION_C=$(uuid)
echo "--- 保固查詢（經 Gateway → Lambda）---"
invoke "Check the warranty for product PROD-003"  --session-id "$SESSION_C" --header "$USER_HEADER: Sarah"
invoke "Is the warranty still valid for PROD-002?" --session-id "$SESSION_C" --header "$USER_HEADER: Sarah"
echo "--- Web Search（經 Gateway）---"
invoke "Search for common Bluetooth headphone troubleshooting tips" --session-id "$SESSION_C" --header "$USER_HEADER: Sarah"
# 日誌是 OpenTelemetry JSON，整行很長；只統計 Gateway 工具名稱（格式為「Target___工具」）出現的次數
echo "--- 近 10 分鐘日誌中出現的 Gateway 工具 ---"
agentcore logs runtime --name CustomerSupport --since 10m \
  | grep -oE '[A-Za-z]+___[A-Za-z_]+' | sort | uniq -c || echo "日誌中尚未看到 Gateway 工具呼叫（日誌可能延遲 1–2 分鐘）"
