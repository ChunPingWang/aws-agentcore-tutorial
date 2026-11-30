# Lab 4｜以 JWT 保護 Runtime 與 Gateway

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）執行並通過。「預期輸出」取自實測紀錄 [`logs/lab4.log`](logs/lab4.log)。各步驟最後的「畫面參考」是 2026-11-01 以 CLI `0.30.0` 拍攝的截圖，**請以文字中的指令為準**。
>
> 檔名說明：本頁舊名為「Security & Observability」。現行工作坊已把 Traces／Logs／CloudWatch 觀測移到 [Lab 5](05-lab5-evaluations.md)，本頁只講驗證。

## 目標

到目前為止，任何人都能呼叫 Agent，而且「使用者是誰」來自可偽造的 Header。這個 Lab 用 **Cognito 發的 JWT** 解決兩件事：

- **誰可以用**：Runtime 與 Gateway 都只接受有效 Token，沒有或偽造 Token 一律拒絕
- **是誰在用**：Agent 從已驗證的 JWT 取出使用者 ID（`sub`），作為記憶的 actorId，並把同一張 Token 帶去呼叫 Gateway

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 15 分鐘（實測兩次部署共約 13 分鐘） |
| 前置條件 | 已完成 [Lab 3](03-lab3-gateway.md) |
| 一鍵執行 | `./scripts/lab4-user-token.sh`（Step 2，**請本人執行**）→ `./scripts/lab4.sh`（其餘步驟） |
| 會產生的 AWS 資源 | Cognito 測試使用者、Gateway `my-gateway-secure`（取代 `my-gateway`）、Runtime 更新 |

---

## Step 1：確認部署狀態

```bash
source ~/.agentcore-env
cd /tmp/workshop/CustomerSupport
agentcore status --json | jq -r '.resources[] | "\(.resourceType) \(.name): \(.deploymentState)"'
```

**預期輸出**：

```
runtime CustomerSupport: deployed
memory SharedMemory: deployed
gateway my-gateway: deployed
```

<details><summary>畫面參考（0.30.0）</summary>

![status](images/l4_01_status.jpg)

</details>

---

## Step 2：建立 Cognito 測試使用者並取得 Token（請本人執行）

**做什麼**：在前置堆疊的 Cognito User Pool 建立一個測試使用者，以帳密登入取得 Token。

**為什麼**：後面每次呼叫都要帶 Token。帳密由操作者本人處理，所以這一步不放在 `lab4.sh` 裡。

```bash
cd ~/tutorial
./scripts/lab4-user-token.sh
```

這支腳本做的事（帳密是工作坊文件提供的測試值，只存在於工作坊建立的 User Pool）：

```bash
POOL=$(aws ssm get-parameter --name /app/customersupport/agentcore/pool_id --query Parameter.Value --output text)
aws cognito-idp admin-create-user --user-pool-id "$POOL" --username workshopuser@example.com \
  --temporary-password 'TempPass1!' --message-action SUPPRESS \
  --user-attributes Name=email,Value=workshopuser@example.com Name=email_verified,Value=true
aws cognito-idp admin-set-user-password --user-pool-id "$POOL" \
  --username workshopuser@example.com --password 'WorkshopPass1!' --permanent
aws cognito-idp initiate-auth --auth-flow USER_PASSWORD_AUTH \
  --client-id "$(aws ssm get-parameter --name /app/customersupport/agentcore/web_client_id --query Parameter.Value --output text)" \
  --auth-parameters "USERNAME=workshopuser@example.com,PASSWORD=WorkshopPass1!" \
  --query 'AuthenticationResult.[AccessToken,RefreshToken]' --output text
#   → 分別寫入 /tmp/workshop/.token 與 /tmp/workshop/.refresh_token（權限 600）
```

**預期輸出**：

```
Access Token 已寫入 /tmp/workshop/.token（長度 1122）
Refresh Token 已寫入 /tmp/workshop/.refresh_token：Access Token 1 小時到期後，lib.sh 的 token() 會自動換新
```

之後在終端機手動操作時，用下面這行取得 Token：

```bash
source ~/tutorial/scripts/lib.sh; set +euo pipefail     # 載入 token() 等函式
TOKEN=$(token)
```

> 💡 **補充說明**
> - **JWT 是什麼？** 登入 Cognito 後拿到的一張「數位通行證」，裡面有使用者 ID（`sub`）、發給哪個 App Client、何時到期，並由 Cognito 簽章。收到的一方用 Cognito 公開的金鑰驗證簽章，偽造或過期都會失敗。
> - Access Token 1 小時到期，而 Lab 4–7 合計超過 1 小時。`token()` 會在剩不到 5 分鐘時用 Refresh Token 自動換新，不需要再輸入密碼。
> - `lib.sh` 開頭有 `set -euo pipefail`，在互動終端機載入後請照上面執行 `set +euo pipefail`，否則任何指令出錯都會關掉終端機。

> ⚠️ **注意**：測試帳密只能用在實驗。正式環境請用 Authorization Code＋PKCE，不要把帳密寫在程式或腳本裡。

<details><summary>畫面參考（0.30.0）</summary>

![建立測試使用者](images/l4_05_workshop_create_user.jpg)

</details>

---

## Step 3：Runtime 改用 CUSTOM_JWT

**做什麼**：在 `agentcore.json` 設定 Runtime 只接受 Cognito 發的 JWT，並允許 `Authorization` Header 傳進程式。

```bash
cd /tmp/workshop/CustomerSupport
ssm() { aws ssm get-parameter --name "/app/customersupport/agentcore/$1" --query Parameter.Value --output text; }
COGNITO_DISCOVERY_URL=$(ssm cognito_discovery_url)
COGNITO_CLIENT_ID=$(ssm client_id)
COGNITO_WEB_CLIENT_ID=$(ssm web_client_id)

DISC="$COGNITO_DISCOVERY_URL" C1="$COGNITO_CLIENT_ID" C2="$COGNITO_WEB_CLIENT_ID" python3 - <<'PY'
import json, os
p = "agentcore/agentcore.json"; c = json.load(open(p))
for r in c["runtimes"]:
    if r["name"] == "CustomerSupport":
        h = r.setdefault("requestHeaderAllowlist", [])
        if "Authorization" not in h: h.append("Authorization")
        r["authorizerType"] = "CUSTOM_JWT"
        r["authorizerConfiguration"] = {"customJwtAuthorizer": {
            "discoveryUrl": os.environ["DISC"], "allowedClients": [os.environ["C1"], os.environ["C2"]]}}
json.dump(c, open(p, "w"), indent=2)
PY
jq '.runtimes[] | {authorizerType, requestHeaderAllowlist}' agentcore/agentcore.json
```

**預期輸出**：

```json
{
  "authorizerType": "CUSTOM_JWT",
  "requestHeaderAllowlist": [
    "X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id",
    "Authorization"
  ]
}
```

> 💡 **補充說明**
> - `discoveryUrl`：Cognito 的 OpenID 設定網址，Runtime 從這裡取得驗證簽章用的公鑰。
> - `allowedClients`：只接受這兩個 App Client（Machine Client、Web Client）發出的 Token。

<details><summary>畫面參考（0.30.0）</summary>

![Runtime JWT 設定](images/l4_04_runtime_jwt_config.jpg)

</details>

---

## Step 4：換上讀取 JWT 的 main.py 並部署

**做什麼**：加入 `pyjwt`，換成會從 JWT 取出使用者 ID 的 `main.py`，先 build 檢查再部署。

```bash
(cd app/CustomerSupport && uv add pyjwt)
cp ~/tutorial/labs/lab4/main_runtime_jwt.py app/CustomerSupport/main.py
agentcore build
agentcore deploy --yes
```

**預期輸出**：

```
✓ synthesizing CloudFormation templates
built project 'CustomerSupport'
...
✓ deploying AgentCore-CustomerSupport-default (usually takes a few minutes)
deployed project 'CustomerSupport' to target 'default'
```

> 💡 **補充說明**
> - `main_runtime_jwt.py` 以 JWT 的 `sub`（Cognito 使用者的固定 ID）作為 actorId，取代可偽造的自訂 Header。
> - 身分來源改變後記憶的 namespace 也跟著換，Lab 2 以 Header「Sarah」存下的記憶不會帶過來。
> - `agentcore build` 只在本機合成 CloudFormation，不會部署，適合先檢查設定有沒有錯。

<details><summary>畫面參考（0.30.0）</summary>

![部署 JWT](images/l4_06_deploy_jwt.jpg)

</details>

---

## Step 5：帶 Token 呼叫

```bash
SESSION_3=$(python3 -c 'import uuid; print(uuid.uuid4())')
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "What'"'"'s the return policy for electronics?"}' \
  --session-id "$SESSION_3" --bearer-token "$TOKEN" --json | jq -r -f sse.jq
```

**預期輸出**：

```
For electronics, here's our return policy:

- **Return Window:** 30 days from the date of purchase
- **Condition Requirements:** Items must be in original packaging and either unused or defective
- **Refund:** You'll receive a full refund to your original payment method
```

<details><summary>畫面參考（0.30.0）</summary>

![帶 Token](images/l4_09_with_token.jpg)

</details>

---

## Step 6：驗證「沒有 Token 就不能用」

**做什麼**：分別用 CLI 與 REST API，在沒有 Token、偽造 Token 的情況下呼叫。

**為什麼**：CLI 發現 Runtime 需要 JWT 時會**在本機先擋下**，請求根本沒送出。要確認 AWS 端真的會拒絕，必須直接打 REST API。

```bash
# 1. CLI：本機檢查
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "hi"}' --session-id "$SESSION_3" --json

# 2. REST API：伺服器端驗證
RUNTIME_ARN=$(agentcore status --json | jq -r '.resources[] | select(.resourceType=="runtime" and .name=="CustomerSupport") | .arn')
ENC_ARN=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=''))" "$RUNTIME_ARN")
URL="https://bedrock-agentcore.us-east-1.amazonaws.com/runtimes/${ENC_ARN}/invocations?qualifier=DEFAULT"
H=(-H 'Content-Type: application/json' -H "X-Amzn-Bedrock-AgentCore-Runtime-Session-Id: $SESSION_3")

curl -s -w '\nHTTP %{http_code}\n' -X POST "$URL" "${H[@]}" -d '{"prompt":"hi"}'
curl -s -w '\nHTTP %{http_code}\n' -X POST "$URL" "${H[@]}" -H 'Authorization: Bearer invalid.token.value' -d '{"prompt":"hi"}'
```

**預期輸出**：

```
Error: CUSTOM_JWT Runtime requires --bearer-token
{"jsonrpc":"2.0","error":{"code":-32001,"message":"Missing Authentication Token"}}
HTTP 401
{"message":"OAuth authorization failed: Failed to parse token"}
HTTP 403
```

> 💡 **補充說明**：驗證安全機制時，要測「伺服器端」。只看 CLI 的錯誤訊息，會誤以為伺服器已經擋下。

<details><summary>畫面參考（0.30.0）</summary>

![CLI 不帶 Token](images/l4_07_no_token_cli.jpg)
![假 Token 403](images/l4_08_invalid_token_403.jpg)

</details>

---

## Step 7：Gateway 改用 JWT（移除後重建）

**做什麼**：刪除 Lab 3 沒有驗證的 `my-gateway`，建立需要 JWT 的 `my-gateway-secure`，重新掛上兩個工具。

**為什麼**：工作坊的做法是移除舊 Gateway、以新名稱重建，避免舊的「無驗證」設定殘留。

```bash
agentcore remove gateway --name my-gateway --yes
agentcore add gateway --name my-gateway-secure --authorizer-type CUSTOM_JWT \
  --authorizer-configuration "$(jq -nc --arg d "$COGNITO_DISCOVERY_URL" --arg c1 "$COGNITO_CLIENT_ID" --arg c2 "$COGNITO_WEB_CLIENT_ID" \
    '{customJwtAuthorizer: {discoveryUrl: $d, allowedClients: [$c1, $c2]}}')"

WARRANTY_LAMBDA_ARN=$(ssm warranty_check_lambda_arn)
jq -n --arg arn "$WARRANTY_LAMBDA_ARN" '{name: "WarrantyCheck", targetType: "lambdaFunctionArn",
  lambdaFunctionArn: {lambdaArn: $arn, toolSchemaFile: "app/CustomerSupport/tool/warranty_schema.json"}}' > /tmp/warranty-target.json
agentcore add gateway-target --gateway my-gateway-secure --target-configuration file:///tmp/warranty-target.json
agentcore add gateway-connector --gateway my-gateway-secure --connector web-search --name WebSearch
```

**預期輸出**：

```
removed gateway with name 'my-gateway' from project
added Gateway 'my-gateway-secure' to 'CustomerSupport'
added Target 'WarrantyCheck' to Gateway 'my-gateway-secure' in 'CustomerSupport'
added Connector Target 'WebSearch' to Gateway 'my-gateway-secure' in 'CustomerSupport'
```

<details><summary>畫面參考（0.30.0：當時是 --discovery-url／--allowed-clients 寫法）</summary>

![重建 Gateway](images/l4_10_recreate_gateway.jpg)

</details>

---

## Step 8：讓 Agent 把使用者 Token 帶去 Gateway，部署並測試

**做什麼**：換上會轉送 `Authorization` 的 MCP Client 與對應的 `main.py`，部署後查保固。

```bash
cp ~/tutorial/labs/lab4/client_gateway_jwt.py app/CustomerSupport/mcp_client/client.py
cp ~/tutorial/labs/lab4/main_gateway_jwt.py   app/CustomerSupport/main.py
agentcore build
agentcore deploy --yes

SESSION_E=$(python3 -c 'import uuid; print(uuid.uuid4())')
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "Check the warranty for PROD-001"}' \
  --session-id "$SESSION_E" --bearer-token "$(token)" --json | jq -r -f sse.jq
```

**預期輸出**：

```
deployed project 'CustomerSupport' to target 'default'
...
Great news! Here's the warranty information for **PROD-001 (Wireless Headphones)**:

- **Warranty Duration:** 12 months
- **Status:** Active ✓
- **Expiration Date:** March 1, 2027
```

> 💡 **補充說明**
> - 使用者的 Token 一路從 Runtime 傳到 Gateway，Gateway 也知道「是誰」在用工具。Lab 7 的 Policy 就靠這個判斷。
> - 每組 `(session, user)` 各有自己的 Agent 與 Gateway Client，不會拿別人的 Token 去呼叫工具。

<details><summary>畫面參考（0.30.0）</summary>

![部署安全 Gateway](images/l4_11_deploy_secure_gateway.jpg)
![經安全 Gateway 查保固](images/l4_12_secure_gateway_test.jpg)

</details>

---

## Step 9：產生測試流量（供 Lab 5 使用）

**做什麼**：在同一個 Session 連續問 5 題，讓 Lab 5 有 Trace 可以觀察與評估。

```bash
SESSION_D=$(python3 -c 'import uuid; print(uuid.uuid4())')
for q in "Hi, my name is Sarah and I recently bought a USB-C Hub" \
         "What's the return policy for accessories?" \
         "Tell me about the USB-C Hub" \
         "Check the warranty for PROD-002" \
         "Do you remember my name?"; do
  echo "### $q"
  agentcore invoke --runtime CustomerSupport --payload "$(jq -nc --arg p "$q" '{prompt: $p}')" \
    --session-id "$SESSION_D" --bearer-token "$(token)" --json | jq -r -f sse.jq
done
```

**預期輸出**（最後一題）：

```
### Do you remember my name?
Yes, I do! Your name is Sarah. 😊
```

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| `請先執行 scripts/lab4-user-token.sh 取得 Token` | 還沒做 Step 2 | 由本人執行 `./scripts/lab4-user-token.sh` |
| `Error: CUSTOM_JWT Runtime requires --bearer-token` | 呼叫時沒帶 Token | 加上 `--bearer-token "$(token)"` |
| HTTP 403 `Failed to parse token` / `expired` | Token 錯誤或過期 | 用 `token()` 取得（會自動換新），或重新執行 `lab4-user-token.sh` |
| Agent 回答中保固工具失敗 | Gateway 收到的請求沒帶 Token | 確認 Step 8 換了 `client_gateway_jwt.py` 與 `main_gateway_jwt.py`，且 Runtime 允許 `Authorization` Header |
| 在終端機 `source lib.sh` 後，打錯一個指令終端機就關了 | `lib.sh` 開了 `set -e` | 載入後執行 `set +euo pipefail` |

---

## 清理

Lab 5–7 會沿用這些資源，**做完先不要刪**。全部做完後依[清理與總結](08-cleanup-and-findings.md)刪除（Cognito 測試使用者會隨前置堆疊一起刪除）。

---

[← 上一步：Lab 3](03-lab3-gateway.md)・[回到 README](../README.md)・[下一步：Lab 5 觀測與評估 →](05-lab5-evaluations.md)
