# Lab 4｜以 JWT 保護 Runtime 與 Gateway

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ⚠️ **版本說明**：本頁的指令與程式碼已更新為現行工作坊（AgentCore CLI `1.3.0`，2026-11-30 比對）。截圖攝於 2026-11-01 以 CLI `0.30.0` 實測，畫面上的指令與輸出可能與現行版本不同；1.3.0 版指令尚未重新實測。

- Runtime 與 Gateway 都改用 Cognito JWT
- 現行工作坊把 Traces／Logs／CloudWatch 觀測移到 Lab 5；本頁保留當時的截圖供對照

對應腳本：[`scripts/lab4.sh`](../scripts/lab4.sh)

## Step 1–2：status 與 traces（traces 現屬 Lab 5）

![agentcore status：Agent、Memory、Gateway 都已部署](images/l4_01_status.jpg)

agentcore status：Agent、Memory、Gateway 都已部署

![agentcore traces list：每次呼叫的 Trace ID 與 Session ID，附 CloudWatch 連結](images/l4_02_traces_list.jpg)

1.3.0 指令為 `agentcore traces runtime list --limit 10`：每次呼叫的 Trace ID 與 Session ID

- `agentcore status` 在 1.3.0 是互動式瀏覽器；腳本用 `agentcore status --json | jq -r '.resources[] | "\(.resourceType) \(.name): \(.deploymentState)"'`

## Step 3：agentcore logs 查看執行日誌（現屬 Lab 5）

![Step 3：agentcore logs 查看執行日誌](images/l4_03_logs.jpg)

- 1.3.0：agentcore logs runtime --name CustomerSupport --since 1h（截圖為舊版的 `agentcore logs --since 30m -n 25`）
- 每行帶 trace_id／span_id，可和 Trace 對照
- 看得到 MCP streamable_http 呼叫過程
- --level、--query 可篩選

## Step 4：Runtime 改用 CUSTOM_JWT

![Step 4：Runtime 改用 CUSTOM_JWT](images/l4_04_runtime_jwt_config.jpg)

- authorizerType: CUSTOM_JWT
- discoveryUrl 指向 Cognito 的 openid-configuration
- allowedClients：Machine Client 與 Web Client
- Header 白名單加入 Authorization，程式才讀得到 Token

> 💡 **重點**：main_runtime_jwt.py（舊檔名 main_step3.py）以 JWT 的 sub 作為 user_id，取代可偽造的自訂 Header。身分來源改變後，Memory 的 namespace 也跟著換新，Lab 2 用 Header 存下的「Sarah」記憶不會帶過來。

## Step 5：加入 pyjwt 並部署

![Step 5：加入 pyjwt 並部署](images/l4_06_deploy_jwt.jpg)

- uv add pyjwt
- 複製 main_runtime_jwt.py → agentcore build → agentcore deploy（1.3.0 以 build 取代舊版的 validate）
- 部署後未帶 Token 的請求會被拒絕

## Step 6：驗證「沒有 Token 就不能用」

![CLI：Agent 設定為 CUSTOM_JWT 但沒有 bearer token → ValidationError](images/l4_07_no_token_cli.jpg)

CLI：Agent 設定為 CUSTOM_JWT 但沒有 bearer token → ValidationError

![直接打 REST API 帶假 Token：HTTP 403 OAuth authorization failed](images/l4_08_invalid_token_403.jpg)

直接打 REST API 帶假 Token：HTTP 403 OAuth authorization failed

## Step 7：建立 Cognito 測試使用者並取得 Token

![Step 7：建立 Cognito 測試使用者並取得 Token](images/l4_05_workshop_create_user.jpg)

- admin-create-user＋admin-set-user-password（工作坊提供的測試帳密）
- initiate-auth USER_PASSWORD_AUTH 取得 Access Token
- 本次由帳號擁有者本人執行，Token 寫入 /tmp/workshop/.token（權限 600）
- Token 約 1 小時到期，repo 提供 lab4-user-token.sh 重新取得

> ⚠️ **注意**：測試帳密只能用在實驗。正式環境請用 Authorization Code＋PKCE，不要寫死帳密。

## Step 8：帶 Token 呼叫：正常回應

![Step 8：帶 Token 呼叫：正常回應](images/l4_09_with_token.jpg)

- agentcore invoke --runtime CustomerSupport --payload '{"prompt": "…"}' --session-id $SESSION_3 --bearer-token "$TOKEN" --json | jq -r -f sse.jq
- 電子產品退貨政策正確回覆
- Runtime 驗證 JWT 簽章、發行者與 client_id 後才放行

## Step 9：Gateway 改為 JWT（移除後重建）

![remove gateway my-gateway → add gateway my-gateway-secure --authorizer-type CUSTOM_JWT → 重加 WarrantyCheck](images/l4_10_recreate_gateway.jpg)

remove gateway my-gateway → add gateway my-gateway-secure --authorizer-type CUSTOM_JWT → 重加 WarrantyCheck 與 WebSearch

1.3.0 的指令（JWT 設定改用一個 JSON 參數；截圖為舊版的 `--discovery-url`／`--allowed-clients`）：

```bash
agentcore remove gateway --name my-gateway --yes
agentcore add gateway --name my-gateway-secure \
  --authorizer-type CUSTOM_JWT \
  --authorizer-configuration "{\"customJwtAuthorizer\":{\"discoveryUrl\":\"$COGNITO_DISCOVERY_URL\",\"allowedClients\":[\"$COGNITO_CLIENT_ID\",\"$COGNITO_WEB_CLIENT_ID\"]}}"
agentcore add gateway-target --gateway my-gateway-secure --target-configuration file:///tmp/warranty-target.json
agentcore add gateway-connector --gateway my-gateway-secure --connector web-search --name WebSearch
```

![部署完成：新 Gateway URL／ARN](images/l4_11_deploy_secure_gateway.jpg)

部署完成：新 Gateway URL／ARN

## Step 10：Token 從 Runtime 傳遞到 Gateway

![Step 10：Token 從 Runtime 傳遞到 Gateway](images/l4_12_secure_gateway_test.jpg)

- client_gateway_jwt.py（舊檔名 client_step4.py）：MCP Client 帶上收到的 Authorization
- main_gateway_jwt.py：每組 (session, user) 各有自己的 Agent 與 Gateway Client，不會用到別人的 Token
- PROD-001 無線耳機：保固 12 個月，有效至 2027-03-01
- 使用者身分一路傳到工具層，Gateway 也能做授權

## Step 11：CloudWatch GenAI Observability（現行工作坊改在 Lab 5 以 CloudWatch Omni 檢視）

![總覽：Session、Trace、Token 成本、錯誤率、節流率](images/l4_13_cw_genai_overview.jpg)

總覽：Session、Trace、Token 成本、錯誤率、節流率

![所有追蹤：每筆的 Span 數、Input/Output、延遲](images/l4_14_cw_traces.jpg)

所有追蹤：每筆的 Span 數、Input/Output、延遲

## Step 12：單一 Trace 的 Span 樹

![Step 12：單一 Trace 的 Span 樹](images/l4_15_cw_trace_detail.jpg)

- invoke_agent → execute_event_loop_cycle → chat／execute_tool
- 看得到用了哪個模型、輸入輸出字元數與成本
- execute_tool WarrantyCheck___check_warranty 即 Gateway 工具
- 完全不用改程式，OpenTelemetry 自動埋點


---

[← 回到 README](../README.md)
