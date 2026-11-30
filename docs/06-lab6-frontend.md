# Lab 6｜聊天前端

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）執行並通過。「預期輸出」取自實測紀錄 [`logs/lab6.log`](logs/lab6.log)。各步驟最後的「畫面參考」是 2026-11-01 拍攝，**請以文字中的指令為準**。

## 目標

給客戶一個聊天網頁。重點在於**瀏覽器直接呼叫 Runtime 的 REST API**，中間不需要自己寫後端 API：

- 一支很小的 Flask 伺服器只負責向 Cognito 取得 Token、送出聊天頁
- 聊天頁的 JavaScript 帶著 JWT 直接呼叫 AgentCore，邊收串流邊顯示
- 本頁以 curl 做「聊天頁做的事」來驗證，並說明在自己電腦上如何開啟網頁

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 5 分鐘（不需重新部署） |
| 前置條件 | 已完成 [Lab 4](04-lab4-security-observability.md)（Runtime 使用 JWT，且有 Token） |
| 一鍵執行 | `./scripts/lab6.sh` |
| 會修改的 AWS 資源 | Cognito Web Client 的登入流程與回呼網址 |

---

## Step 1：安裝前端套件並放入程式

**做什麼**：加入 Flask 與 boto3，放入 `frontend.py`（伺服器）與 `index.html`（聊天頁）。

```bash
source ~/.agentcore-env
cd /tmp/workshop/CustomerSupport
(cd app/CustomerSupport && uv add flask boto3)
mkdir -p app/CustomerSupport/frontend/templates
touch app/CustomerSupport/frontend/__init__.py
cp ~/tutorial/labs/lab6/frontend.py app/CustomerSupport/frontend/frontend.py
cp ~/tutorial/labs/lab6/index.html  app/CustomerSupport/frontend/templates/index.html
```

**預期輸出**（`uv add` 節錄）：

```
Installed 7 packages in 6ms
+ blinker==1.9.0
+ flask==3.1.3
+ itsdangerous==2.2.0
+ jinja2==3.1.6
+ markupsafe==3.0.4
+ werkzeug==3.1.9
```

> 💡 **補充說明：frontend.py 做什麼**
> - 用 `list_agent_runtimes` 找出名稱以 `_CustomerSupport` 結尾的 Runtime，取得 ARN。
> - 以 Lab 4 的測試帳密向 Cognito 取得 Access Token，連同 Runtime ARN 填進 `index.html`。
> - **為什麼不用 boto3 呼叫 Agent？** boto3 的 `invoke_agent_runtime` 使用 AWS SigV4 簽章；Runtime 改成 JWT 模式後，需要的是 `Authorization: Bearer <JWT>`，所以改由瀏覽器以 `fetch` 直接呼叫 REST API。

<details><summary>畫面參考（0.30.0）</summary>

![安裝套件與設定 Client](images/l6_01_deps_cognito_client.jpg)

</details>

---

## Step 2：設定 Cognito Web Client

**做什麼**：允許 Web Client 使用帳密登入，並設定本機網頁的回呼網址。

```bash
POOL=$(aws ssm get-parameter --name /app/customersupport/agentcore/pool_id --query Parameter.Value --output text)
WEB=$(aws ssm get-parameter --name /app/customersupport/agentcore/web_client_id --query Parameter.Value --output text)
aws cognito-idp update-user-pool-client --user-pool-id "$POOL" --client-id "$WEB" \
  --explicit-auth-flows ALLOW_USER_PASSWORD_AUTH ALLOW_REFRESH_TOKEN_AUTH \
  --supported-identity-providers COGNITO --allowed-o-auth-flows code \
  --allowed-o-auth-scopes openid email profile --allowed-o-auth-flows-user-pool-client \
  --callback-urls "http://localhost:8501/" --logout-urls "http://localhost:8501/" --no-cli-pager > /dev/null \
  && echo "Web Client 已更新"
```

**預期輸出**：

```
Web Client 已更新
```

> 💡 `ALLOW_REFRESH_TOKEN_AUTH` 也必須保留，Lab 4 自動換新 Token 靠的就是它。

---

## Step 3：以 REST API 做聊天頁做的事

**做什麼**：用 curl 送出和聊天頁相同的請求：同一個 Session 連續問 4 題。

**為什麼**：CloudShell 無法把 8501 埠開給你的瀏覽器，所以用 curl 驗證同一個 API。網頁本身的作法見 Step 4。

```bash
source ~/tutorial/scripts/lib.sh; set +euo pipefail      # 載入 token()
RUNTIME_ARN=$(agentcore status --json | jq -r '.resources[] | select(.resourceType=="runtime" and .name=="CustomerSupport") | .arn')
ENC_ARN=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1],safe=''))" "$RUNTIME_ARN")
URL="https://bedrock-agentcore.us-east-1.amazonaws.com/runtimes/${ENC_ARN}/invocations?qualifier=DEFAULT"
SID=$(python3 -c 'import uuid; print(uuid.uuid4())')

chat() {
  curl -sS -N -X POST "$URL" \
    -H "Authorization: Bearer $(token)" -H "Content-Type: application/json" \
    -H "X-Amzn-Bedrock-AgentCore-Runtime-Session-Id: $SID" \
    -d "$(jq -nc --arg p "$1" '{prompt: $p}')"
}

for q in "What products do you have?" "Check warranty for PROD-002" "My name is Alex" "What's my name?"; do
  echo "### $q"
  chat "$q" | jq -Rs '{body: .}' | jq -r -f sse.jq     # 把串流片段還原成整段文字
done

chat "What's my name?" | head -6                       # 再問一次，這次看原始串流格式
```

**預期輸出**（節錄）：

```
### What products do you have?
I'd be happy to help you explore our product catalog, Sarah!
... I apologize, but I'm unable to retrieve a general product catalog list at the moment. However, I can help you find specific products if you're looking for something in particular!
### Check warranty for PROD-002
Great news, Sarah! Here's the warranty information for PROD-002:

**Product:** Smart Watch
**Warranty Duration:** 24 months
**Status:** Active ✓
**Expiration Date:** January 15, 2028
### My name is Alex
Thank you for letting me know, Alex! I apologize for the confusion - I'll make sure to address you correctly going forward.
### What's my name?
Your name is Alex - as you just told me!
```

原始串流（SSE）是每個片段一行 `data: "…"`，實測長這樣（片段切法每次不同）：

```
data: "Your"

data: " name is Alex -"

data: " as"
```

> 💡 **補充說明**
> - **REST API 的三個要素**：網址 `/runtimes/<URL 編碼的 Runtime ARN>/invocations?qualifier=DEFAULT`、`Authorization: Bearer <JWT>`、`X-Amzn-Bedrock-AgentCore-Runtime-Session-Id`（同一個值就是同一段對話）。
> - **SSE 串流**：前端邊收邊顯示，使用者會看到字一個個跑出來。`sse.jq` 做的就是把所有 `data:` 片段接起來。
> - **為什麼一開口就叫 Sarah？** 這個 Token 屬於 `workshopuser@example.com`，Lab 4 時這位使用者自稱 Sarah，記憶以 JWT 的 `sub` 存了下來。同一個 Session 改說自己是 Alex，Agent 就以當下對話為準。

<details><summary>畫面參考（0.30.0）</summary>

![REST API Session 延續](images/l6_02_rest_api_session.jpg)

</details>

---

## Step 4（選用）：在自己的電腦開啟聊天頁

**做什麼**：在**自己的電腦**（不是 CloudShell）執行 Flask 伺服器，用瀏覽器開啟聊天頁。

**前提**：電腦上已設定好同一個 AWS 帳號的 CLI 憑證（區域 us-east-1），並安裝 uv。

```bash
git clone https://github.com/ChunPingWang/aws-agentcore-tutorial.git && cd aws-agentcore-tutorial/labs/lab6
mkdir -p templates && cp index.html templates/
AWS_REGION=us-east-1 uv run --with flask --with boto3 python frontend.py
# 看到 Runtime ARN 與「Running on …:8501」後，用瀏覽器開啟 http://localhost:8501
```

> ⚠️ **注意**：這一步本次**沒有實測**（CloudShell 無法開放 8501 埠）。`frontend.py` 會以 Lab 4 的測試帳密自動登入 Cognito，只能用在實驗環境。

<details><summary>畫面參考：聊天頁（以同一份 index.html 在本機渲染，內容取自 Step 3 的實測回應）</summary>

![聊天頁初始畫面](images/l6_03_chat_ui_initial.jpg)
![對話示意](images/l6_04_chat_ui_conversation.jpg)

</details>

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| curl 回 HTTP 401／403 | Token 沒帶或過期 | 用 `$(token)` 取得（會自動換新） |
| curl 回 HTTP 404 | ARN 沒有 URL 編碼，或區域不對 | 照 Step 3 用 `urllib.parse.quote` 編碼；網址區域要和 Runtime 相同 |
| 換了 Session ID 就不記得 Alex | 「Alex」只說在這段對話裡，長期記憶還沒擷取或擷取的是 Sarah | 這是預期行為；同一位 JWT 使用者的長期記憶以先前的對話為準 |
| 問「What products do you have?」列不出商品 | `get_product_info` 只支援關鍵字搜尋，沒有「列出全部」 | 工具設計的限制；要支援就新增一個列出商品的工具 |
| `frontend.py` 啟動時 `No AWS region configured` | 沒設定區域 | 加上 `AWS_REGION=us-east-1` |

---

## 清理

本 Lab 只修改了 Cognito Web Client 的設定，會隨前置堆疊一起刪除。Lab 7 會繼續使用這些資源。

---

[← 上一步：Lab 5](05-lab5-evaluations.md)・[回到 README](../README.md)・[下一步：Lab 7 Policy →](07-lab7-policy.md)
