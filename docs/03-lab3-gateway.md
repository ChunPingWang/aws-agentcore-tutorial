# Lab 3｜以 Gateway 提供 Lambda 與 Web Search 工具

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁指令已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）重新執行並通過，完整輸出見 [`logs/lab3.log`](logs/lab3.log)。下方截圖仍是 2026-11-01 以 CLI `0.30.0` 拍攝，畫面上的指令可能不同，**請以文字中的指令與「1.3.0 實測結果」一節為準**。

- 既有 Lambda 不改一行程式
- Gateway 提供 MCP 端點，Agent 自動發現工具
- 現行工作坊在這裡加入 AWS 受管的 Web Search connector（取代舊版 Lab 1 的 Exa MCP）

對應腳本：[`scripts/lab3.sh`](../scripts/lab3.sh)

## ✅ 1.3.0 實測結果（2026-11-30）

| 檢查項目 | 預期 | 實測 |
|---|---|---|
| 新增 Gateway、Lambda Target、Web Search Connector | 三行 `added …` | ✅ |
| `uv add "mcp ~= 1.24.0"` | 安裝 MCP Client | ✅ 會把預設的 mcp 2.3.0 降到 1.24.0 |
| 部署 | deployed | ✅ 約 6 分鐘 |
| 保固查詢 PROD-003 | Laptop Stand，6 個月，已過期 | ✅ Expired（2026-01-01 到期） |
| 保固查詢 PROD-002 | Smart Watch，24 個月，有效 | ✅ Active（2028-01-15 到期） |
| Web Search：藍牙耳機疑難排解 | 經 Gateway 搜尋網路後整理 | ✅ 回答重新配對、干擾、清潔等步驟 |
| 日誌確認工具來源 | 出現 `WebSearch___WebSearch` | ✅ |

> 💡 **初學者重點**
> - **Gateway 解決什麼問題？** 公司裡已經有 Lambda、REST API 等既有服務。Gateway 把它們包成 MCP 工具，Agent 不用複製別人的程式碼，只要連上 Gateway 就能「發現」並呼叫這些工具。
> - **Target 與 Connector**：Lambda 是你自己的 Target（要提供工具 Schema）；Web Search 是 AWS 受管的 Connector，一行指令就加好。
> - **工具名稱怎麼來的？** Gateway 會在工具前面加上 Target 名稱，中間用三個底線：`WarrantyCheck___check_warranty`、`WebSearch___WebSearch`。Lab 7 寫 Cedar 政策時會用到這個名稱。
> - **Agent 記得 Sarah**：回答開頭就叫「Hi Sarah」，因為 Lab 2 的長期記憶仍在作用。

> ⚠️ **注意**：這一版的 Gateway 還沒有驗證，任何知道網址的人都能呼叫。實測時 Lab 3 完成後立即接著做 Lab 4（以 JWT 重建 Gateway），不要長時間留著。

完整輸出：[`logs/lab3.log`](logs/lab3.log)


## Step 1：取得 Lambda ARN 與工具 Schema

![Step 1：取得 Lambda ARN 與工具 Schema](images/l3_01_lambda_schema.jpg)

- 從 SSM 讀 warranty_check_lambda_arn
- warranty_schema.json 定義 check_warranty(product_id)
- description 寫清楚用途與回傳內容，模型靠它選工具

## Step 2：新增 Gateway、Lambda Target 與 Web Search Connector

![agentcore add gateway --name my-gateway；add gateway-target --type lambda-function-arn](images/l3_02_add_gateway.jpg)

1.3.0 的指令（截圖為舊版的 `--type lambda-function-arn` 寫法）：

```bash
agentcore add gateway --name my-gateway

cat > /tmp/warranty-target.json <<JSON
{
  "name": "WarrantyCheck",
  "targetType": "lambdaFunctionArn",
  "lambdaFunctionArn": {
    "lambdaArn": "${WARRANTY_LAMBDA_ARN}",
    "toolSchemaFile": "app/CustomerSupport/tool/warranty_schema.json"
  }
}
JSON
agentcore add gateway-target --gateway my-gateway --target-configuration file:///tmp/warranty-target.json

agentcore add gateway-connector --gateway my-gateway --connector web-search --name WebSearch
```

- Lambda target 改用設定檔描述（ARN＋工具 Schema）
- Connector target 不需要 ARN 或 Schema；部署時 CLI 會授權 Gateway 的服務角色呼叫 Web Search
- `add gateway` 不再需要 `--runtimes`

![agentCoreGateways：WarrantyCheck target、authorizerType NONE（Lab 4 再加上 JWT）](images/l3_03_gateway_config.jpg)

agentCoreGateways：WarrantyCheck target、authorizerType NONE（Lab 4 再加上 JWT）

## Step 3：更新 MCP Client 並部署

![client.py 新增 get_gateway_mcp_client()，URL 由環境變數 AGENTCORE_GATEWAY_MY_GATEWAY_URL 注入](images/l3_04_copy_code_deploy.jpg)

client.py 的 get_gateway_mcp_client()：URL 由環境變數 AGENTCORE_GATEWAY_MY_GATEWAY_URL 注入

- 現行版本先執行 `uv add "mcp ~= 1.24.0"`
- 注入的是 Gateway 的 base URL，程式要自己補上 `/mcp` 才是 MCP 端點
- main.py 只剩一個 MCP Client（Gateway），保固 Lambda 與網搜都從它來

![部署完成：輸出 Gateway URL／ID 與 Target ID](images/l3_05_deploy_gateway.jpg)

部署完成：輸出 Gateway URL／ID 與 Target ID

## Step 4：測試保固查詢

![PROD-003 筆電架：保固 6 個月，已過期](images/l3_06_warranty_prod003.jpg)

PROD-003 筆電架：保固 6 個月，已過期

![同一 Session 問 PROD-002 智慧手錶：保固 24 個月，有效至 2028-01-15](images/l3_07_warranty_prod002.jpg)

同一 Session 問 PROD-002 智慧手錶：保固 24 個月，有效至 2028-01-15

## Step 5：測試 Web Search（1.3.0 實測通過）

```bash
agentcore invoke --runtime CustomerSupport \
  --payload '{"prompt": "Search for common Bluetooth headphone troubleshooting tips"}' \
  --session-id $SESSION_C \
  --header "X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id: Sarah" --json | jq -r -f sse.jq

# 確認實際呼叫了哪個工具
agentcore logs runtime --name CustomerSupport --since 10m | grep -oE '[A-Za-z]+___[A-Za-z_]+' | sort | uniq -c
```

## 主控台：Gateway 與 Target

![閘道 CustomerSupport-my-gateway：Ready](images/l3_08_console_gateway_list.jpg)

閘道 CustomerSupport-my-gateway：Ready

![傳入身分驗證「無授權」；目標 WarrantyCheck 類型 Lambda、協定 MCP](images/l3_09_console_gateway_target.jpg)

傳入身分驗證「無授權」；目標 WarrantyCheck 類型 Lambda、協定 MCP

> 注意這時 Gateway 是沒有驗證的，任何知道 URL 的人都能呼叫工具，Lab 4 會修正。


---

[← 回到 README](../README.md)
