# Lab 3｜以 Gateway 提供既有 Lambda 與 Web Search

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）執行並通過。「預期輸出」取自實測紀錄 [`logs/lab3.log`](logs/lab3.log)。各步驟最後的「畫面參考」是 2026-11-01 以 CLI `0.30.0` 拍攝的截圖，**請以文字中的指令為準**。

## 目標

公司裡已經有一支查保固的 Lambda（前置堆疊建立的 `workshop-warranty-check`）。不複製它的程式碼，而是透過 **AgentCore Gateway** 把它變成 Agent 可以呼叫的 MCP 工具，並加上 AWS 受管的 Web Search。

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 10 分鐘（實測部署約 6 分鐘） |
| 前置條件 | 已完成 [Lab 2](02-lab2-memory.md) |
| 一鍵執行 | `./scripts/lab3.sh` |
| 會產生的 AWS 資源 | Gateway `my-gateway`、兩個 Target（WarrantyCheck、WebSearch）、Runtime 更新 |

> ⚠️ 這個 Gateway **還沒有驗證**，任何知道網址的人都能呼叫工具。做完本 Lab 請接著做 [Lab 4](04-lab4-security-observability.md)，不要長時間留著。

---

## Step 1：取得 Lambda ARN 與工具 Schema

**做什麼**：從 SSM 讀出保固 Lambda 的 ARN，並放入描述這個工具的 Schema 檔。

**為什麼**：Gateway 需要知道「呼叫哪支 Lambda」以及「這個工具叫什麼、要什麼參數」。Schema 裡的 `description` 是給模型看的，模型靠它決定何時使用這個工具。

```bash
source ~/.agentcore-env
cd /tmp/workshop/CustomerSupport
WARRANTY_LAMBDA_ARN=$(aws ssm get-parameter --name /app/customersupport/agentcore/warranty_check_lambda_arn \
  --query Parameter.Value --output text)
echo "Lambda ARN: $WARRANTY_LAMBDA_ARN"

mkdir -p app/CustomerSupport/tool
cp ~/tutorial/labs/lab3/warranty_schema.json app/CustomerSupport/tool/warranty_schema.json
jq -r '.[0] | "\(.name): \(.description)"' app/CustomerSupport/tool/warranty_schema.json
```

**預期輸出**：

```
Lambda ARN: arn:aws:lambda:us-east-1:************:function:workshop-warranty-check
check_warranty: Check the warranty status of a product by its product ID (e.g. PROD-001). Returns warranty duration, status (active/expired), and expiration date.
```

<details><summary>畫面參考（0.30.0）</summary>

![Lambda ARN 與 Schema](images/l3_01_lambda_schema.jpg)

</details>

---

## Step 2：新增 Gateway、Lambda Target 與 Web Search Connector

**做什麼**：宣告一個 Gateway，在上面掛兩個工具來源。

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

**預期輸出**：

```
added Gateway 'my-gateway' to 'CustomerSupport'
added Target 'WarrantyCheck' to Gateway 'my-gateway' in 'CustomerSupport'
added Connector Target 'WebSearch' to Gateway 'my-gateway' in 'CustomerSupport'
```

> 💡 **補充說明**
> - **Target**：你自己的服務（這裡是 Lambda），要提供 ARN 與工具 Schema。
> - **Connector**：AWS 受管的工具（這裡是 Web Search），不需要 ARN 或 Schema，部署時 CLI 會授權 Gateway 的服務角色呼叫它。
> - 此時 `agentcore.json` 裡 Gateway 的 `authorizerType` 是 `NONE`，Lab 4 會改成 JWT。

<details><summary>畫面參考（0.30.0：當時是 --type lambda-function-arn 寫法）</summary>

![add gateway](images/l3_02_add_gateway.jpg)
![gateway 設定](images/l3_03_gateway_config.jpg)

</details>

---

## Step 3：加入 MCP Client 並換上新版 main.py

**做什麼**：安裝 MCP 套件，放入連線 Gateway 的 `client.py` 與新版 `main.py`。

**為什麼**：Gateway 對外是一個 MCP 伺服器。Agent 透過 MCP Client 連上它，就會「發現」Gateway 上所有工具，不必在程式裡逐一寫死。

```bash
T=~/tutorial/labs/lab3
mkdir -p app/CustomerSupport/mcp_client
touch app/CustomerSupport/mcp_client/__init__.py
(cd app/CustomerSupport && uv add "mcp ~= 1.24.0")
cp $T/client.py app/CustomerSupport/mcp_client/client.py
cp $T/main.py   app/CustomerSupport/main.py
```

**預期輸出**（`uv add` 節錄）：

```
Installed 5 packages in 6ms
+ httpx-sse==0.4.3
- mcp==2.3.0
+ mcp==1.24.0
+ pydantic-settings==2.16.3
+ python-dotenv==1.2.4
```

> 💡 **補充說明**
> - 工作坊釘選 `mcp ~= 1.24.0`，uv 會把預設的 2.x 降版，這是預期行為。
> - Gateway 的網址由 Runtime 以環境變數 `AGENTCORE_GATEWAY_MY_GATEWAY_URL` 注入（變數名稱取自 Gateway 名稱）。注入的是 base URL，`client.py` 會自己補上 `/mcp`。

<details><summary>畫面參考（0.30.0）</summary>

![client.py](images/l3_04_copy_code_deploy.jpg)

</details>

---

## Step 4：部署

```bash
agentcore deploy --yes
agentcore status --json | jq -r '.resources[] | "\(.resourceType) \(.name): \(.deploymentState)"'
```

**預期輸出**（約 6 分鐘）：

```
deployed project 'CustomerSupport' to target 'default'
runtime CustomerSupport: deployed
memory SharedMemory: deployed
gateway my-gateway: deployed
```

<details><summary>畫面參考（0.30.0）</summary>

![部署 Gateway](images/l3_05_deploy_gateway.jpg)

</details>

---

## Step 5：測試保固查詢（經 Gateway → Lambda）

```bash
USER_HEADER="X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id"
SESSION_C=$(python3 -c 'import uuid; print(uuid.uuid4())')
ask() { agentcore invoke --runtime CustomerSupport --payload "$(jq -nc --arg p "$1" '{prompt: $p}')" \
          --session-id "$SESSION_C" --header "$USER_HEADER: Sarah" --json | jq -r -f sse.jq; }

ask "Check the warranty for product PROD-003"
ask "Is the warranty still valid for PROD-002?"
```

**預期輸出**（節錄）：

```
Hi Sarah! I've checked the warranty information for product PROD-003:

**Product:** Laptop Stand
**Warranty Duration:** 6 months
**Status:** Expired
**Expiration Date:** January 1, 2026
...
Great news, Sarah! I've checked the warranty for product PROD-002:

**Product:** Smart Watch
**Warranty Duration:** 24 months
**Status:** ✅ Active
**Expiration Date:** January 15, 2028
```

> 💡 回答開頭叫「Sarah」，是因為 Lab 2 的長期記憶仍在作用。

<details><summary>畫面參考（0.30.0）</summary>

![PROD-003](images/l3_06_warranty_prod003.jpg)
![PROD-002](images/l3_07_warranty_prod002.jpg)

</details>

---

## Step 6：測試 Web Search（經 Gateway）

**做什麼**：問 Lab 1 答不出來的那一題。

```bash
ask "Search for common Bluetooth headphone troubleshooting tips"
```

**預期輸出**（節錄）：

```
Hi Sarah! I've found some helpful Bluetooth headphone troubleshooting tips for you. Here are the most common solutions:

## **Quick Fixes to Try First:**

1. **Restart Everything**
...
2. **Forget and Re-Pair**
...
```

---

## Step 7：從日誌確認呼叫了哪些工具

**做什麼**：確認答案真的來自 Gateway 的工具，而不是模型自己編的。

```bash
sleep 60     # 日誌約有 1 分鐘延遲
agentcore logs runtime --name CustomerSupport --since 10m \
  | grep -oE '[A-Za-z]+___[A-Za-z_]+' | sort | uniq -c
```

**預期輸出**（`N` 是出現次數，每次不同；實測確認有 `WebSearch___WebSearch`）：

```
      N WarrantyCheck___check_warranty
      N WebSearch___WebSearch
```

> 💡 **補充說明**：Gateway 會在工具前加上 Target 名稱，中間是**三個底線**：`WarrantyCheck___check_warranty`、`WebSearch___WebSearch`。Lab 7 寫 Cedar 政策時就是用這個名稱。日誌是 OpenTelemetry JSON、每行很長，所以只擷取工具名稱計次；同一次呼叫可能在多個事件中出現。

<details><summary>畫面參考（0.30.0：主控台的 Gateway 與 Target）</summary>

![Gateway 清單](images/l3_08_console_gateway_list.jpg)
![Target 與無授權](images/l3_09_console_gateway_target.jpg)

</details>

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| Agent 說沒有保固工具 | Gateway 還沒部署好，或 `main.py` 沒換成 Lab 3 版本 | 確認 `gateway my-gateway: deployed`；重新 `cp` 後再部署 |
| `uv add` 失敗 | 不在 `app/CustomerSupport` 目錄執行 | 照 Step 3 用括號 `( cd … && uv add … )` |
| 日誌查不到工具名稱 | 日誌延遲 | 等 1–2 分鐘再查 |
| `--target-configuration` 讀不到檔案 | 少了 `file://` 前綴，或路徑不是絕對路徑 | 用 `file:///tmp/warranty-target.json`（三個斜線） |

---

## 清理

Lab 4 會刪除這個沒有驗證的 Gateway、改建 `my-gateway-secure`，所以**直接接著做 Lab 4**。全部做完後依[清理與總結](08-cleanup-and-findings.md)刪除。

---

[← 上一步：Lab 2](02-lab2-memory.md)・[回到 README](../README.md)・[下一步：Lab 4 JWT 驗證 →](04-lab4-security-observability.md)
