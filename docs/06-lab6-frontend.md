# Lab 6｜客戶聊天介面

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁指令已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）重新執行並通過，完整輸出見 [`logs/lab6.log`](logs/lab6.log)。下方截圖仍是 2026-11-01 以 CLI `0.30.0` 拍攝，畫面上的指令可能不同，**請以文字中的指令與「1.3.0 實測結果」一節為準**。

- Flask 伺服器向 Cognito 取 Token 並注入頁面
- 瀏覽器直接呼叫 AgentCore REST API

對應腳本：[`scripts/lab6.sh`](../scripts/lab6.sh)

## ✅ 1.3.0 實測結果（2026-11-30）

| 檢查項目 | 預期 | 實測 |
|---|---|---|
| `uv add flask boto3`、複製 `frontend.py` 與 `index.html` | 安裝成功 | ✅ flask 3.1.3 |
| 開啟 Web Client 的 `USER_PASSWORD_AUTH` 與 OAuth 設定 | 更新成功 | ✅ |
| 以 JWT 直接呼叫 Runtime REST API（聊天頁做的事） | 串流回應 | ✅ 4 個問句都有回應 |
| 同一個 Session 內延續對話 | 說「My name is Alex」後再問名字 | ✅ `Your name is Alex - as you just told me!` |

> 💡 **初學者重點**
> - **聊天頁怎麼呼叫 Agent？** 瀏覽器直接 `POST https://bedrock-agentcore.<區域>.amazonaws.com/runtimes/<URL 編碼的 Runtime ARN>/invocations`，帶上 `Authorization: Bearer <JWT>` 與 `X-Amzn-Bedrock-AgentCore-Runtime-Session-Id`。中間不需要自己的後端 API。
> - **SSE 串流**：回應是一行一行的 `data: "…"`，前端邊收邊顯示，所以使用者會看到字一個個跑出來。`lab6.sh` 第一題會印出原始格式讓你比較。
> - **為什麼一開口就叫 Sarah？** 這個 Token 屬於 `workshopuser@example.com`，Lab 4 時這個使用者自稱 Sarah，記憶以 JWT 的 `sub` 為 actorId 存下來了。同一 session 改說自己是 Alex，Agent 就以當下對話為準。

> ⚠️ **實測發現**
> - 「What products do you have?」答不出商品清單：`get_product_info` 只支援關鍵字搜尋，沒有「列出全部」的功能。這是工作坊工具的設計，不是部署問題。要支援就得新增一個列出商品的工具。
> - CloudShell 無法把 8501 埠開給瀏覽器，所以沒有啟動 Flask 伺服器（它會用測試帳密自動登入 Cognito），以 curl 呼叫同一個 REST API 代替。在自己電腦上要看畫面，可執行 `cd app/CustomerSupport && uv run python frontend/frontend.py` 後開啟 `http://localhost:8501`。

完整輸出：[`logs/lab6.log`](logs/lab6.log)


## Step 1：安裝套件並設定 Cognito Web Client

![Step 1：安裝套件並設定 Cognito Web Client](images/l6_01_deps_cognito_client.jpg)

- uv add flask boto3
- 建立 frontend/frontend.py 與 templates/index.html
- update-user-pool-client：允許 USER_PASSWORD_AUTH、callback http://localhost:8501/

> 💡 **重點**：為何不用 boto3 呼叫 Agent？invoke_agent_runtime 走 SigV4，JWT 模式的 Runtime 需要 Authorization: Bearer，所以由瀏覽器以 fetch 直接呼叫 REST API。

- 現行版本的 frontend.py 以 `list_agent_runtimes` API 找出名稱以 `_CustomerSupport` 結尾的 Runtime 取得 ARN，不再讀 `agentcore/.cli/deployed-state.json`
- scripts/lab6.sh 的 curl 驗證改從 `agentcore status --json` 取得 Runtime ARN

## Step 2：聊天頁（index.html）

![初始畫面：快速按鈕（商品、退貨、保固、記憶）。以工作坊 index.html 本機渲染，ARN 已遮蔽](images/l6_03_chat_ui_initial.jpg)

初始畫面：快速按鈕（商品、退貨、保固、記憶）。以工作坊 index.html 本機渲染，ARN 已遮蔽

![對話示意：內容取自下一頁 curl 實測的回應](images/l6_04_chat_ui_conversation.jpg)

對話示意：內容取自下一頁 curl 實測的回應

> CloudShell 無法把 8501 埠開給瀏覽器，所以 UI 截圖是用同一份 index.html 在本機渲染，API 行為以 curl 實測。

## Step 3：以 curl 做聊天頁做的事：Session 延續

![Step 3：以 curl 做聊天頁做的事：Session 延續](images/l6_02_rest_api_session.jpg)

- POST /runtimes/{ARN}/invocations?qualifier=DEFAULT
- Header：Authorization Bearer＋Runtime-Session-Id
- 同一 Session：「我叫 Alex」→「我叫什麼？」→ 答 Alex
- 新 Session：不知道名字（只找到先前的退款紀錄記憶）


---

[← 回到 README](../README.md)
