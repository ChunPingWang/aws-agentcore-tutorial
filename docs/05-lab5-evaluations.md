# Lab 5｜觀測與評估

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）執行並通過。「預期輸出」取自實測紀錄 [`logs/lab5.log`](logs/lab5.log)。各步驟最後的「畫面參考」是 2026-11-01 以 CLI `0.30.0` 拍攝的截圖，**請以文字中的指令為準**。

## 目標

Agent 上線後要回答兩個問題：**它做了什麼？做得好不好？**

- **觀測**：每次呼叫都留下 Trace，看得到呼叫了哪些模型與工具
- **線上評估**：持續抽樣正式流量，由評估器（LLM-as-a-judge）自動打分
- **隨需評估**：現在就對指定範圍打分，並示範提供標準答案（ground truth）

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 15 分鐘（實測部署＋等待 Trace 索引 5 分鐘，共約 11 分鐘；線上評估結果要再等 15–30 分鐘） |
| 前置條件 | 已完成 [Lab 4](04-lab4-security-observability.md)（有 Token，且 Lab 4 Step 9 產生了流量）；[前置準備](00-prerequisites.md) Step 5 已開啟 Transaction Search |
| 一鍵執行 | `./scripts/lab5.sh` |
| 會產生的 AWS 資源 | 線上評估設定 `QualityMonitor`、評估結果日誌群組 |

> 💡 **三個名詞**：一次 invoke 是一條 **Trace**；Trace 裡的每個步驟（呼叫模型、呼叫工具）是 **Span**；同一個 `--session-id` 的多條 Trace 組成一個 **Session**。評估器依類型對 Trace 或 Session 打分。

---

## Step 1：查看 Trace

**做什麼**：列出最近的 Trace。

```bash
source ~/.agentcore-env
cd /tmp/workshop/CustomerSupport
agentcore traces runtime list --limit 10
```

**預期輸出**（ID 每次不同）：

```
TRACE ID                         TIMESTAMP            SESSION ID
6b0d15163a8c08483180c30011cac71e 2026-11-30 06:18:00Z f33a60be-e8bf-4d37-a9de-ca08c21c4e4a
6b0d151028663d724ee4bcf5442eebaa 2026-11-30 06:17:57Z f33a60be-e8bf-4d37-a9de-ca08c21c4e4a
...
```

> 💡 前五筆是同一個 SESSION ID，就是 Lab 4 Step 9 在同一段對話問的 5 題。

<details><summary>畫面參考（0.30.0：當時在 Lab 4，指令是 traces list）</summary>

![traces list](images/l4_02_traces_list.jpg)

</details>

---

## Step 2：查看執行日誌

**做什麼**：查看 Runtime 的日誌，可依等級或關鍵字篩選。

```bash
agentcore logs runtime --name CustomerSupport --since 1h --level error
agentcore logs runtime --name CustomerSupport --since 1h | grep -oE '[A-Za-z]+___[A-Za-z_]+' | sort | uniq -c
```

**預期結果**：第一行沒有輸出代表最近一小時沒有錯誤；第二行列出 Gateway 工具名稱與出現次數（例如 `WarrantyCheck___check_warranty`）。

> 💡 日誌是 OpenTelemetry 格式的 JSON，每行都帶 `traceId`／`spanId`，可以和 Step 1 的 Trace 對照。整行很長，用 `grep -o` 只取需要的部分比較好讀。

<details><summary>畫面參考（0.30.0：日誌與 CloudWatch GenAI Observability）</summary>

![logs](images/l4_03_logs.jpg)
![GenAI Observability 總覽](images/l4_13_cw_genai_overview.jpg)
![所有追蹤](images/l4_14_cw_traces.jpg)
![單一 Trace 的 Span 樹：invoke_agent → execute_event_loop_cycle → chat／execute_tool](images/l4_15_cw_trace_detail.jpg)

</details>

---

## Step 3：新增並部署線上評估

**做什麼**：建立 `QualityMonitor`，對 100% 的流量用 4 個內建評估器打分。

```bash
agentcore add online-eval --name QualityMonitor --agent CustomerSupport \
  --evaluators Builtin.GoalSuccessRate Builtin.Correctness Builtin.ToolSelectionAccuracy Builtin.Conciseness \
  --sampling-rate 100 --enable-on-create true
agentcore deploy --yes
agentcore status --json | jq -r '.resources[] | "\(.resourceType) \(.name): \(.deploymentState)"'
```

**預期輸出**：

```
added online-eval config 'QualityMonitor' to 'CustomerSupport'
...
deployed project 'CustomerSupport' to target 'default'
runtime CustomerSupport: deployed
memory SharedMemory: deployed
online-eval QualityMonitor: deployed
gateway my-gateway-secure: deployed
```

> 💡 **四個評估器**
>
> | 評估器 | 問的問題 | 單位 |
> |---|---|---|
> | GoalSuccessRate | 使用者的目標達成了嗎？ | Session |
> | Correctness | 回答正確嗎？ | Trace |
> | ToolSelectionAccuracy | 選對工具了嗎？ | Trace |
> | Conciseness | 夠簡潔嗎？ | Trace |
>
> `--sampling-rate 100` 是實驗用；正式環境可調低以控制評估成本。

<details><summary>畫面參考（0.30.0）</summary>

![add online-eval](images/l5_01_add_online_eval.jpg)
![部署](images/l5_02_deploy_eval.jpg)

</details>

---

## Step 4：產生測試互動

```bash
source ~/tutorial/scripts/lib.sh; set +euo pipefail      # 載入 token()
SESSION_EVAL=$(python3 -c 'import uuid; print(uuid.uuid4())')
for q in "What can you tell me about the Smart Watch? What's the price and warranty?" \
         "I bought headphones last week but they're not working. What's the return policy for audio products?" \
         "Check the warranty status for product PROD-001" \
         "I want to return my USB-C Hub. What's the policy, and can you check if it's still under warranty?" \
         "What kind of support can you provide? List your capabilities."; do
  echo "### $q"
  agentcore invoke --runtime CustomerSupport --payload "$(jq -nc --arg p "$q" '{prompt: $p}')" \
    --session-id "$SESSION_EVAL" --bearer-token "$(token)" --json | jq -r -f sse.jq
done
```

**預期結果**（實測回答重點）：

| 問題 | 回答重點 |
|---|---|
| Smart Watch 價格與保固 | $249.99，24 個月，有效至 2028-01-15 |
| 耳機退貨（audio） | 30 天；15 天內可全額退款，之後僅限瑕疵品換貨 |
| PROD-001 保固 | 12 個月，有效至 2027-03-01 |
| USB-C Hub 退貨＋保固 | 配件 14 天、需未使用與原包裝、只能換貨或購物金；保固有效至 2027-06-20 |
| 能力說明 | 商品、保固、退貨政策；還不能直接處理退款（Lab 7 才加入退款工具） |

<details><summary>畫面參考（0.30.0）</summary>

![測試互動](images/l5_03_eval_traffic.jpg)
![測試互動結束](images/l5_04_eval_traffic_end.jpg)

</details>

---

## Step 5：隨需評估

**做什麼**：等 Trace 索引完成後，對最近 1 天的流量打分，看各評估器的平均與 0 分評語。

```bash
sleep 300      # 等 Trace 索引，約 5 分鐘
RUNTIME_ID=$(aws bedrock-agentcore-control list-agent-runtimes \
  --query "agentRuntimes[?starts_with(agentRuntimeName, 'CustomerSupport')].agentRuntimeId | [0]" --output text)
echo "Runtime ID: $RUNTIME_ID"
agentcore eval ondemand evaluate --agent "$RUNTIME_ID" \
  --evaluators Builtin.GoalSuccessRate Builtin.Correctness Builtin.Faithfulness Builtin.Conciseness \
  --lookback-days 1 --json > /tmp/workshop/eval-run.json

jq -r '[.. | objects | select(.evaluatorId)] | group_by(.evaluatorId)[]
  | "\(.[0].evaluatorId) n=\(length) avg=\((map(.value)|add/length*100|round)/100)"' /tmp/workshop/eval-run.json
jq -r '.. | objects | select(.evaluatorId and .value == 0) | "\(.evaluatorId): \(.explanation // "" | .[0:200])"' /tmp/workshop/eval-run.json
```

**預期輸出**（涵蓋當天 Lab 2–5 的全部流量）：

```
Runtime ID: CustomerSupport_default_CustomerSupport-XXXXXXXXXX
Builtin.Conciseness n=19 avg=0.42
Builtin.Correctness n=19 avg=0.89
Builtin.Faithfulness n=19 avg=0.91
Builtin.GoalSuccessRate n=9 avg=1
Builtin.Correctness: The context given only contains a single user message asking 'Do you know anything about me?' with no prior system information, user profile, or tool output ...
Builtin.Faithfulness: ... The assistant's response fabricates specific details - name 'Sarah', email ...
Builtin.Conciseness: The user asked for 'common Bluetooth headphone troubleshooting tips.' The response delivers a lengthy, heavily formatted list ...
```

> 💡 **補充說明：讀懂分數**
> - `--agent` 要給部署後的 **Runtime ID**，不是專案裡的名稱 `CustomerSupport`。
> - **得 0 分的那一題其實答對了**：Lab 2 問「Do you know anything about me?」，Agent 正確說出 Sarah 的資料。但長期記憶是在呼叫模型前注入的，評估器只看得到 Trace 裡的使用者訊息、看不到記憶，就判定為「捏造」。**分數低不一定代表 Agent 錯，要讀評語。**
> - Conciseness 平均只有 0.42：客服回答普遍偏長、格式繁複，是可以改 system prompt 改善的地方。

<details><summary>畫面參考（0.30.0：當時以 run eval 取得 GoalSuccessRate 0.86、Correctness 0.88）</summary>

![run eval](images/l5_05_run_eval.jpg)

</details>

---

## Step 6：提供標準答案再評分

**做什麼**：針對「Do you remember my name?」這一題，告訴評估器正確答案是什麼，再評一次 Correctness。

**為什麼**：Step 5 看到評估器因為看不到記憶而誤判。提供標準答案後，評估器就能拿回答和答案直接比對。

```bash
SESSION_MEM=$(python3 -c 'import uuid; print(uuid.uuid4())')
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "Do you remember my name?"}' \
  --session-id "$SESSION_MEM" --bearer-token "$(token)" --json | jq -r -f sse.jq

# 找出這次呼叫的 Trace ID（索引需要時間，最多重試 6 分鐘）
for _ in $(seq 1 24); do
  TRACE_MEM=$(agentcore traces runtime list --name CustomerSupport --since 30m | grep "$SESSION_MEM" | awk '{print $1}' | head -1)
  [ -n "$TRACE_MEM" ] && break; sleep 15
done
echo "session: $SESSION_MEM / trace: $TRACE_MEM"

GT=$(jq -nc --arg s "$SESSION_MEM" --arg t "$TRACE_MEM" \
  '[{context: {spanContext: {sessionId: $s, traceId: $t}}, expectedResponse: {text: "The customer'\''s name is Sarah."}}]')
agentcore eval ondemand evaluate --agent "$RUNTIME_ID" --evaluators Builtin.Correctness \
  --trace-id "$TRACE_MEM" --lookback-days 1 --ground-truth "$GT" > /tmp/workshop/eval-gt.json
jq '.results[] | {value, label, explanation}' /tmp/workshop/eval-gt.json
```

**預期輸出**：

```
Yes, Sarah! I remember your name. 😊
session: 21507cbf-25db-42dd-9718-396ef0e7bf3f / trace: 6b0d17f13d8291623a44ba5a4b67a757
{
  "value": 1,
  "label": "Correct",
  "explanation": "The agent response correctly identifies the customer's name as Sarah, which matches the expected response. ..."
}
```

> 💡 剛索引完的 Span 偶爾還查不到，`evaluate` 會失敗；`scripts/lab5.sh` 會自動每 15 秒重試。

---

## Step 7：查看線上評估結果

**做什麼**：查出 `QualityMonitor` 的 ID，彙整它的評分紀錄。

**為什麼**：線上評估在 **Session 閒置結束後**（約 15 分鐘）才評分，所以剛跑完通常是空的。實測在 Lab 7 結束時（約 25 分鐘後）重查才有結果。

```bash
OE_ID=$(agentcore eval online-eval list --json \
  | jq -r '.onlineEvaluationConfigs[] | select(.onlineEvaluationConfigName | contains("QualityMonitor")) | .onlineEvaluationConfigId')
echo "Online eval ID: $OE_ID"
agentcore eval online-eval logs --id "$OE_ID" --since 90m | sed -E 's/^[^ ]+ +//' \
  | jq -r 'select(.attributes) | .attributes | [."gen_ai.evaluation.name", ."gen_ai.evaluation.score.value"] | @tsv' \
  | awk -F'\t' '{n[$1]++; s[$1]+=$2} END {for (k in n) printf "%s n=%d avg=%.2f\n", k, n[k], s[k]/n[k]}'
```

**預期輸出**（Session 結束後；剛建立時沒有任何輸出）：

```
Online eval ID: CustomerSupport_default_QualityMonitor-XXXXXXXXXX
Builtin.ToolSelectionAccuracy n=14 avg=1.00
Builtin.GoalSuccessRate n=5 avg=1.00
Builtin.Correctness n=16 avg=0.84
Builtin.Conciseness n=16 avg=0.50
```

> 💡 **補充說明**
> - 線上 vs 隨需：線上評估是「持續監控正式流量」；隨需評估是「現在就打分」，適合改完 prompt 後立即比較。
> - 日誌每行是「時間＋JSON」，`sed` 先去掉時間，`jq` 取出評估器名稱與分數，`awk` 計算平均。
> - 現行工作坊另外示範在 CloudWatch Omni 檢視分數並建立告警，本教材沒有使用 Omni。

<details><summary>畫面參考（0.30.0：當時是 evals history、logs evals）</summary>

![評估歷史與日誌](images/l5_06_evals_history_logs.jpg)

</details>

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| `traces runtime list` 沒有資料 | Transaction Search 沒開，或還在 `PENDING` | 檢查 `aws xray get-trace-segment-destination`，見[前置準備](00-prerequisites.md) Step 5 |
| `ondemand evaluate` 找不到 Agent | `--agent` 給了專案名稱 | 改給 Step 5 查出的 Runtime ID |
| 帶 `--trace-id` 評估失敗 | Span 還沒索引 | 等 15 秒重試 |
| 線上評估日誌是空的 | Session 還沒結束 | 等 15–30 分鐘再查，或先用隨需評估 |
| 記憶類問題被判 0 分 | 評估器看不到注入的記憶 | 讀評語；用 Step 6 的標準答案再評 |

---

## 清理

線上評估會持續對新流量打分（產生評估費用）。Lab 6–7 會繼續產生流量，**全部做完後**依[清理與總結](08-cleanup-and-findings.md)一起刪除。只做到這裡就要停下時，直接執行清理頁的步驟即可。

---

[← 上一步：Lab 4](04-lab4-security-observability.md)・[回到 README](../README.md)・[下一步：Lab 6 聊天前端 →](06-lab6-frontend.md)
