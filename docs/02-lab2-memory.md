# Lab 2｜加入長期記憶

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁指令已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）重新執行並通過，完整輸出見 [`logs/lab2.log`](logs/lab2.log)。下方截圖仍是 2026-11-01 以 CLI `0.30.0` 拍攝，畫面上的指令可能不同，**請以文字中的指令與「1.3.0 實測結果」一節為準**。

- Memory：SEMANTIC（事實）＋SUMMARIZATION（摘要）
- 以 Custom-User-Id Header 區隔使用者

對應腳本：[`scripts/lab2.sh`](../scripts/lab2.sh)

## ✅ 1.3.0 實測結果（2026-11-30）

| 檢查項目 | 預期 | 實測 |
|---|---|---|
| `agentcore add memory` | `added memory 'SharedMemory'` | ✅ |
| 部署 | `runtime …: deployed`、`memory SharedMemory: deployed` | ✅ 約 7 分鐘（建立 Memory 是最慢的部分） |
| Session A：Sarah 自我介紹 | 一般回應 | ✅ |
| 等 2 分鐘，全新 Session B 問「Do you know anything about me?」 | 記得名字、偏好 email、買了 Smart Watch | ✅ 三項都答對 |
| 讀回長期記憶（`/users/Sarah/facts`） | 擷取出的事實 | ✅ 3 筆（見下方） |
| 換成 Alex 問「What did I just buy?」 | 不知道，且不能洩漏 Sarah 的資料 | ✅ 請對方提供訂單編號 |

SEMANTIC 策略從對話中擷取出的事實（`agentcore memory record list`）：

```
The user's name is Sarah.
The user prefers email updates.
The user recently bought a Smart Watch.
```

> 💡 **初學者重點**
> - **短期記憶 vs 長期記憶**：同一個 `--session-id` 內本來就記得上下文（Session 延續）；Memory 的價值是「換了 session、甚至 Runtime 重啟後仍記得」。所以測試刻意用全新的 Session B。
> - **為什麼要等 2 分鐘？** 長期記憶是非同步擷取的：對話先存成事件，背景再整理成事實。立刻問可能還查不到。
> - **Namespace 隔離**：記憶存在 `/users/{actorId}/facts`，Sarah 與 Alex 的 actorId 不同，所以互相看不到。
> - **安全提醒**：這裡的 actorId 來自自訂 Header，呼叫端可以任意填寫。Lab 4 會改成從 JWT 取得。

完整輸出：[`logs/lab2.log`](logs/lab2.log)


## Step 1–4：新增 Memory 與允許自訂 Header

![agentcore add memory --name SharedMemory --strategies SEMANTIC,SUMMARIZATION --expiry 30](images/l2_01_add_memory.jpg)

agentcore add memory --name SharedMemory --strategies SEMANTIC,SUMMARIZATION --event-expiry-duration 30（1.3.0 的參數名稱；截圖為舊版的 --expiry）

![requestHeaderAllowlist 加入 X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id](images/l2_02_header_allowlist.jpg)

requestHeaderAllowlist 加入 X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id

## session.py：把記憶接到 Strands

```
def get_memory_session_manager(session_id, actor_id):
    config = AgentCoreMemoryConfig(
        memory_id=MEMORY_ID,
        session_id=session_id,
        actor_id=actor_id,
        retrieval_config={
          f"/users/{actor_id}/facts":
              RetrievalConfig(top_k=3, relevance_score=0.3),
          f"/summaries/{actor_id}/{session_id}":
              RetrievalConfig(top_k=3, relevance_score=0.5),
        })
    return AgentCoreMemorySessionManager(config, REGION)

# main.py
user_id = context.request_headers.get(
  "X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id")
agent = get_or_create_agent(session_id, user_id)

# 現行版本：每組 (session, user) 各有一個 Agent
_agents = {}
def get_or_create_agent(session_id, user_id):
    key = (session_id, user_id)
    if key not in _agents:
        _agents[key] = Agent(...)
    return _agents[key]
```

**兩層記憶**

- 短期：同一 Session 的對話事件
- 長期 facts：依 actor 抽取的事實（名字、偏好、購買）
- 長期 summaries：每個 Session 的摘要
- actor_id 決定隔離範圍，是安全邊界
- Agent 以 (session_id, user_id) 為鍵快取，請求不會被另一位使用者的 Agent 服務（舊版是單一全域 Agent）

> 程式碼為節錄，完整版在 labs/lab2/session.py。

## Step 5：部署 Memory

![第一次加 Memory 的部署，建立 SharedMemory 與兩個策略](images/l2_03_deploy_memory.jpg)

第一次加 Memory 的部署，建立 SharedMemory 與兩個策略

![以 Sonnet 4.5 版本重新部署完成，輸出 Memory ARN／ID](images/l2_04_deploy_memory.jpg)

以 Sonnet 4.5 版本重新部署完成，輸出 Memory ARN／ID

## Step 6：Session A：Sarah 自我介紹

![Step 6：Session A：Sarah 自我介紹](images/l2_05_sarah_session_a.jpg)

- agentcore invoke --runtime CustomerSupport --payload '{"prompt": "…"}' --session-id $SESSION_A --header "X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id: Sarah" --json | jq -r -f sse.jq
- 「我叫 Sarah，偏好 Email 通知，最近買了 Smart Watch」
- Agent 確認偏好並主動提供後續協助

## Step 7：等 2 分鐘，新 Session B 問「你知道我什麼？」

![Step 7：等 2 分鐘，新 Session B 問「你知道我什麼？」](images/l2_09_sarah_session_b.jpg)

- 長期記憶抽取是非同步的，工作坊建議等 2 分鐘
- 全新 Session ID，同一位使用者 Sarah
- Agent 正確說出名字、Email 偏好、購買 Smart Watch 與日期

> 💡 **重點**：這就是「跨 Session 記得客戶」：Session 不同，但 actor 相同。

現行工作坊另外示範直接讀回長期記憶（腳本已加入）：

```bash
MEMORY_ID=$(agentcore memory list --json | jq -r '.memories[] | select(.id | contains("SharedMemory")) | .id')
agentcore memory record list --id "$MEMORY_ID" --namespace "/users/Sarah/facts" --json \
  | jq -r '.memoryRecordSummaries[].content.text'
```

## Step 8：換成 Alex：確認記憶隔離

![Step 8：換成 Alex：確認記憶隔離](images/l2_10_alex_isolated.jpg)

- Custom-User-Id: Alex 問「我剛剛買了什麼？」
- Agent 表示沒有訂單資訊，請提供細節
- Sarah 的記憶不會外洩給其他使用者

> ⚠️ **注意**：Lab 2 的 user id 來自自訂 Header，任何人都能偽造；Lab 4 改由 JWT 的 sub 取得。

## 主控台：Memory 資源與策略

![記憶體詳細資訊：事件過期 30 天、狀態作用中](images/l2_07_console_memory_detail.jpg)

記憶體詳細資訊：事件過期 30 天、狀態作用中

![兩個內建策略（語義、摘要）；可觀測性顯示 Create events 與擷取次數](images/l2_08_console_memory_strategies.jpg)

兩個內建策略（語義、摘要）；可觀測性顯示 Create events 與擷取次數

## Step 9：主控台：代理程式總覽

![Step 9：主控台：代理程式總覽](images/l2_11_console_agents.jpg)

- Bedrock AgentCore → 代理程式
- CustomerSupport_CustomerSupport 執行時期
- 工作階段、Trace、錯誤率、P90 延遲一目了然
- 錯誤數來自前面模型未開通時的呼叫


---

[← 回到 README](../README.md)
