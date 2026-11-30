# Lab 2｜加入長期記憶

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）執行並通過。「預期輸出」取自實測紀錄 [`logs/lab2.log`](logs/lab2.log)。各步驟最後的「畫面參考」是 2026-11-01 以 CLI `0.30.0` 拍攝的截圖，**請以文字中的指令為準**。

## 目標

讓 Agent 在**不同的對話（Session）之間記得客戶**：

- 加入 AgentCore Memory，使用 SEMANTIC（事實）與 SUMMARIZATION（摘要）兩種策略
- Sarah 在 Session A 自我介紹，2 分鐘後在全新的 Session B 問「你知道我什麼？」，Agent 答得出來
- 新使用者 Alex 查不到 Sarah 的資料

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 12 分鐘（實測部署約 7 分鐘＋等待記憶擷取 2 分鐘） |
| 前置條件 | 已完成 [Lab 1](01-lab1-prototype.md)，Runtime 為 `deployed` |
| 一鍵執行 | `./scripts/lab2.sh` |
| 會產生的 AWS 資源 | Memory `SharedMemory`（含兩個策略），Runtime 更新 |

---

## Step 1：新增 Memory 資源

**做什麼**：在專案中宣告一個 Memory。

**為什麼**：一個指令同時設定兩層記憶。`--event-expiry-duration 30` 是短期記憶（原始對話事件）保留 30 天；`--strategies` 決定長期記憶要擷取什麼。

```bash
source ~/.agentcore-env
cd /tmp/workshop/CustomerSupport
agentcore add memory --name SharedMemory --strategies SEMANTIC,SUMMARIZATION --event-expiry-duration 30
```

**預期輸出**：

```
✓ reading project spec file at '/tmp/workshop/CustomerSupport/agentcore/agentcore.json'
✓ updating project spec file at '/tmp/workshop/CustomerSupport/agentcore/agentcore.json'
added memory 'SharedMemory' to 'CustomerSupport'
```

> 💡 **補充說明**
>
> | 策略 | 擷取什麼 | 存放的 namespace |
> |---|---|---|
> | SEMANTIC | 事實：名字、偏好、買過什麼 | `/users/{actorId}/facts` |
> | SUMMARIZATION | 每段對話的摘要 | `/summaries/{actorId}/{sessionId}` |
>
> namespace 裡的 `{actorId}` 讓每位使用者的記憶自動分開，這就是記憶隔離的安全邊界。

<details><summary>畫面參考（0.30.0：當時參數名稱是 --expiry）</summary>

![add memory](images/l2_01_add_memory.jpg)

</details>

---

## Step 2：加入記憶的 Session Manager

**做什麼**：放入 `memory/session.py`，把 AgentCore Memory 接到 Strands Agent。

```bash
T=~/tutorial/labs/lab2
mkdir -p app/CustomerSupport/memory
touch app/CustomerSupport/memory/__init__.py
cp $T/session.py app/CustomerSupport/memory/session.py
```

> 💡 **補充說明：session.py 重點**
>
> ```python
> MEMORY_ID = os.getenv("MEMORY_SHAREDMEMORY_ID")   # 部署後由 Runtime 自動注入
>
> def get_memory_session_manager(session_id, actor_id):
>     retrieval_config = {
>         f"/users/{actor_id}/facts":            RetrievalConfig(top_k=3, relevance_score=0.3),
>         f"/summaries/{actor_id}/{session_id}": RetrievalConfig(top_k=3, relevance_score=0.3),
>     }
>     return AgentCoreMemorySessionManager(AgentCoreMemoryConfig(
>         memory_id=MEMORY_ID, session_id=session_id, actor_id=actor_id,
>         retrieval_config=retrieval_config), REGION)
> ```
>
> 每次對話前，它會到兩個 namespace 取回最相關的 3 筆記憶，附加到模型的提示中；對話後把事件寫回 Memory。

---

## Step 3：換上使用記憶的 main.py

**做什麼**：用新版 `main.py` 取代 Lab 1 的版本。

**為什麼**：Agent 現在需要知道「這是哪段對話、哪位使用者」，才能取用對的記憶。

```bash
cp ~/tutorial/labs/lab2/main.py app/CustomerSupport/main.py
grep "get_or_create_agent\|custom-user-id" app/CustomerSupport/main.py
```

**預期輸出**（節錄）：

```
def get_or_create_agent(session_id, user_id):
    user_id = context.request_headers['x-amzn-bedrock-agentcore-runtime-custom-user-id']
    agent = get_or_create_agent(session_id, user_id)
```

> 💡 **補充說明**
> - `session_id` 來自 `--session-id`；`user_id` 先從自訂 Header 取得（Lab 4 會改成從 JWT 取得）。
> - Agent 以 `(session_id, user_id)` 為鍵各建一個，請求不會被另一位使用者的 Agent 服務，也讀不到別人的記憶。

---

## Step 4：允許自訂 User-Id Header

**做什麼**：在 `agentcore.json` 的 Runtime 設定加入 `requestHeaderAllowlist`。

**為什麼**：Runtime 只會把**列在允許清單上**的 Header 轉給你的程式。沒有加的話，`context.request_headers[...]` 會直接 `KeyError`。

```bash
python3 - <<'PY'
import json
p = "agentcore/agentcore.json"; c = json.load(open(p))
for r in c["runtimes"]:
    if r["name"] == "CustomerSupport":
        h = r.setdefault("requestHeaderAllowlist", [])
        if "X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id" not in h:
            h.append("X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id")
json.dump(c, open(p, "w"), indent=2)
PY
jq '.runtimes[] | {name, requestHeaderAllowlist}' agentcore/agentcore.json
```

**預期輸出**：

```json
{
  "name": "CustomerSupport",
  "requestHeaderAllowlist": [
    "X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id"
  ]
}
```

> 💡 也可以直接用編輯器打開 `agentcore/agentcore.json`，在 `CustomerSupport` Runtime 裡手動加上這一段。

<details><summary>畫面參考（0.30.0）</summary>

![header allowlist](images/l2_02_header_allowlist.jpg)

</details>

---

## Step 5：部署

```bash
agentcore deploy --yes
agentcore status --json | jq -r '.resources[] | "\(.resourceType) \(.name): \(.deploymentState)"'
```

**預期輸出**（約 7 分鐘，建立 Memory 是最慢的部分）：

```
✓ deploying AgentCore-CustomerSupport-default (usually takes a few minutes)
deployed project 'CustomerSupport' to target 'default'
runtime CustomerSupport: deployed
memory SharedMemory: deployed
```

> 💡 Memory 若顯示 `local-only`，代表只寫在設定檔、還沒建到 AWS，請再執行一次 `agentcore deploy --yes`。

<details><summary>畫面參考（0.30.0）</summary>

![deploy memory](images/l2_03_deploy_memory.jpg)
![deploy 完成](images/l2_04_deploy_memory.jpg)

</details>

---

## Step 6：Session A：Sarah 自我介紹

**做什麼**：以使用者 Sarah 的身分，在一個新的 Session 告訴 Agent 自己的資料。

```bash
USER_HEADER="X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id"
SESSION_A=$(python3 -c 'import uuid; print(uuid.uuid4())')
agentcore invoke --runtime CustomerSupport \
  --payload '{"prompt": "My name is Sarah and I prefer email updates. I recently bought a Smart Watch."}' \
  --session-id "$SESSION_A" --header "$USER_HEADER: Sarah" --json | jq -r -f sse.jq
```

**預期輸出**：

```
Hello Sarah! Welcome, and thank you for your recent Smart Watch purchase!

I've noted that you prefer email updates. How can I help you today with your Smart Watch? ...
```

<details><summary>畫面參考（0.30.0）</summary>

![Session A](images/l2_05_sarah_session_a.jpg)

</details>

---

## Step 7：等 2 分鐘，在新的 Session B 問「你知道我什麼？」

**做什麼**：換一個全新的 Session ID（使用者仍是 Sarah），問 Agent 記得什麼。

**為什麼**：同一個 Session 內本來就記得上下文（Session 延續），那不需要 Memory。換新 Session 還答得出來，才證明是長期記憶在作用。

```bash
sleep 120          # 長期記憶在背景非同步擷取，需要一點時間
SESSION_B=$(python3 -c 'import uuid; print(uuid.uuid4())')
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "Do you know anything about me?"}' \
  --session-id "$SESSION_B" --header "$USER_HEADER: Sarah" --json | jq -r -f sse.jq
```

**預期輸出**：

```
Hello Sarah!

Yes, I have some information about you from our system:

- Your name is **Sarah**
- You prefer to receive updates via **email**
- You recently purchased a **Smart Watch**
```

<details><summary>畫面參考（0.30.0）</summary>

![Session B](images/l2_09_sarah_session_b.jpg)

</details>

---

## Step 8：讀回 Sarah 的長期記憶

**做什麼**：直接查詢 Memory，看 SEMANTIC 策略擷取出哪些事實。

```bash
MEMORY_ID=$(agentcore memory list --json | jq -r '.memories[] | select(.id | contains("SharedMemory")) | .id')
echo "$MEMORY_ID"
agentcore memory record list --id "$MEMORY_ID" --namespace "/users/Sarah/facts" --json \
  | jq -r '.memoryRecordSummaries[].content.text'
```

**預期輸出**：

```
CustomerSupport_default_SharedMemory-XXXXXXXXXX
The user's name is Sarah.
The user prefers email updates.
The user recently bought a Smart Watch.
```

> 💡 **補充說明**
> - 不加 `--json` 的 `agentcore memory list` 會進入互動模式，在腳本中會報 `interactive mode requires a TTY`。
> - SEMANTIC 策略也會從「問句」推論事實。例如問「PROD-003 的保固還有效嗎？」可能被存成「使用者擁有 PROD-003」。擷取出的記憶要當成可能出錯、需要檢查與刪除的資料。

<details><summary>畫面參考（0.30.0：主控台的 Memory 與策略）</summary>

![Memory 詳細資訊](images/l2_07_console_memory_detail.jpg)
![兩個策略](images/l2_08_console_memory_strategies.jpg)

</details>

---

## Step 9：換成 Alex，確認記憶隔離

**做什麼**：以從沒來過的使用者 Alex 問「我剛買了什麼？」。

```bash
SESSION_NEW_USER=$(python3 -c 'import uuid; print(uuid.uuid4())')
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "What did I just buy?"}' \
  --session-id "$SESSION_NEW_USER" --header "$USER_HEADER: Alex" --json | jq -r -f sse.jq
```

**預期輸出**：

```
I'd be happy to help you find information about your recent purchase! However, I don't have access to your order history or account information with the tools currently available to me.

To assist you better, could you please provide:
- Your order number, or
- The product name or ID from your order confirmation
```

> ⚠️ **注意**：從 Sarah 換成 Alex，只是改了 Header 的值，沒有任何東西驗證「真的是 Alex」。任何人都能偽造這個 Header 去讀別人的記憶。[Lab 4](04-lab4-security-observability.md) 會改成從已驗證的 JWT 取得使用者身分。

<details><summary>畫面參考（0.30.0）</summary>

![Alex 隔離](images/l2_10_alex_isolated.jpg)
![主控台代理程式總覽](images/l2_11_console_agents.jpg)

</details>

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| 呼叫時出現 `KeyError: 'x-amzn-bedrock-agentcore-runtime-custom-user-id'` | 沒做 Step 4，或沒帶 `--header` | 檢查 `requestHeaderAllowlist`，重新部署；呼叫時帶上 Header |
| Session B 說不認識 Sarah | 記憶還沒擷取完成 | 再等 1–2 分鐘重問；用 Step 8 確認是否已有事實 |
| `memory SharedMemory: local-only` | 只改了設定檔還沒部署成功 | 再執行 `agentcore deploy --yes` |
| `interactive mode requires a TTY` | `memory list` 沒加 `--json` | 加上 `--json` |

---

## 清理

Lab 3–7 會沿用這個 Memory，**做完先不要刪**。全部做完後依[清理與總結](08-cleanup-and-findings.md)刪除。

---

[← 上一步：Lab 1](01-lab1-prototype.md)・[回到 README](../README.md)・[下一步：Lab 3 Gateway →](03-lab3-gateway.md)
