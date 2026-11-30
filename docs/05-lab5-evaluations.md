# Lab 5｜觀測與評估 Agent 品質

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁指令已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）重新執行並通過，完整輸出見 [`logs/lab5.log`](logs/lab5.log)。下方截圖仍是 2026-11-01 以 CLI `0.30.0` 拍攝，畫面上的指令可能不同，**請以文字中的指令與「1.3.0 實測結果」一節為準**。

- 線上評估：持續抽樣打分數
- 隨需評估：針對一段時間的 Session 批次評分
- 現行工作坊的 Lab 5 名為「Observing Agent in CloudWatch Omni」，分三頁：Traces／Logs、Continuous evaluation、Inspect with Omni。Omni 的網頁與 IDE 操作本 repo 未實作

對應腳本：[`scripts/lab5.sh`](../scripts/lab5.sh)

## ✅ 1.3.0 實測結果（2026-11-30）

| 檢查項目 | 預期 | 實測 |
|---|---|---|
| `agentcore traces runtime list` | 列出 Trace 與 Session | ✅ 每次 invoke 一條 Trace |
| 新增並部署線上評估 `QualityMonitor` | `online-eval QualityMonitor: deployed` | ✅ |
| 5 筆測試互動 | 正常回答 | ✅ |
| 隨需評估（`eval ondemand evaluate`，回看 1 天） | 每個評估器都有分數 | ✅ 19 條 Trace、9 個 Session |
| 提供標準答案再評 Correctness | `Correct` | ✅ `value: 1`、`label: Correct` |
| 線上評估日誌 | 有評分紀錄 | ✅ 剛跑完是空的；約 25 分鐘後（Lab 7 結束時）重查已有紀錄，見下方 |

隨需評估的摘要（涵蓋當天 Lab 2–5 的全部流量）：

| 評估器 | 筆數 | 平均 | 說明 |
|---|---|---|---|
| GoalSuccessRate | 9（session） | **1.00** | 每段對話都達成目標 |
| Correctness | 19（trace） | **0.89** | 唯一的 0 分是 Lab 2 記憶測試，見下方 |
| Faithfulness | 19 | **0.91** | 同上 |
| Conciseness | 19 | **0.42** | 回答普遍偏長、格式繁複（客服 Agent 的通病） |

線上評估（`QualityMonitor`，取樣 100%）在 Lab 7 結束時的紀錄摘要，涵蓋 Lab 5 之後的流量：

| 評估器 | 筆數 | 平均 |
|---|---|---|
| ToolSelectionAccuracy | 14 | **1.00** |
| GoalSuccessRate | 5 | **1.00** |
| Correctness | 16 | **0.84** |
| Conciseness | 16 | **0.50** |

其中一筆評語：*The user requested a warranty check for PROD-001. The assistant called the WarrantyCheck tool with the correct product_id … The response matches the tool output exactly*。

摘要指令（日誌每行是「時間＋JSON」）：

```bash
agentcore eval online-eval logs --id "$OE_ID" --since 90m | sed -E 's/^[^ ]+ +//' \
  | jq -r 'select(.attributes) | .attributes | [."gen_ai.evaluation.name", ."gen_ai.evaluation.score.value"] | @tsv' \
  | awk -F'	' '{n[$1]++; s[$1]+=$2} END {for (k in n) printf "%s n=%d avg=%.2f
", k, n[k], s[k]/n[k]}'
```

> 💡 **初學者重點**
> - **Trace、Span、Session**：一次 invoke 是一條 Trace；Trace 裡的每個步驟（呼叫模型、呼叫工具）是 Span；同一個 `--session-id` 的多條 Trace 組成一個 Session。評估器依類型對 Trace 或 Session 打分。
> - **線上 vs 隨需評估**：線上評估是「持續抽樣監控正式流量」；隨需評估是「現在就對指定範圍打分」，適合改完 prompt 後立即比較。
> - **LLM-as-a-judge 的盲點（實測最有價值的發現）**：Lab 2 問「Do you know anything about me?」，Agent 正確回答 Sarah 的資料，卻得到 Correctness 0、Faithfulness 0，評語是「回答捏造了名字與聯絡偏好」。原因是長期記憶在模型呼叫前注入，評估器只看得到 Trace 中的使用者訊息，看不到記憶內容。分數低不一定代表 Agent 錯，要讀評語。
> - **標準答案（ground truth）**：Step 5 告訴評估器「正確答案是 The customer's name is Sarah」，同樣的記憶題就得到 Correct。需要精準判斷時，提供標準答案比讓評估器自己推測可靠。

> ⚠️ **實測調整**
> - `lab5.sh` 原本逐行印出 70 多筆分數，改為先印各評估器的平均，再列出得 0 分的評語。
> - 線上評估要等 session 閒置結束（約 15 分鐘）才會評分，所以 Step 7 剛跑完是空的。腳本最後一行可以稍後單獨再執行。
> - 現行工作坊的 Lab 5 以 CloudWatch Omni 檢視遙測；本 repo 以 CLI 驗證，未建立 Omni（避免額外的 IAM 角色與帳號層級設定）。

完整輸出：[`logs/lab5.log`](logs/lab5.log)

## 觀測：Traces 與 Logs（由 Lab 4 移入）

```bash
agentcore traces runtime list --limit 10
agentcore traces runtime get <trace-id> --output trace.json
agentcore logs runtime --name CustomerSupport --since 1h --level error
agentcore logs runtime --name CustomerSupport --since 1h --query "warranty"
```

當時的截圖見 [Lab 4](04-lab4-security-observability.md) 的 Step 1–3 與 Step 11–12。

## Step 1–2：新增線上評估並部署

![add online-eval QualityMonitor：GoalSuccessRate、Correctness、ToolSelectionAccuracy，抽樣 100%](images/l5_01_add_online_eval.jpg)

add online-eval QualityMonitor：GoalSuccessRate、Correctness、ToolSelectionAccuracy，抽樣 100%

1.3.0 的指令（參數改為 `--agent`／`--evaluators`，並多了 Conciseness）：

```bash
agentcore add online-eval \
  --name QualityMonitor \
  --agent CustomerSupport \
  --evaluators Builtin.GoalSuccessRate Builtin.Correctness Builtin.ToolSelectionAccuracy Builtin.Conciseness \
  --sampling-rate 100 \
  --enable-on-create true
```

![部署後輸出 online-evaluation-config ARN](images/l5_02_deploy_eval.jpg)

部署後輸出 online-evaluation-config ARN

## Step 3：產生 5 筆測試互動

![智慧手錶、耳機退貨、PROD-001 保固、USB-C Hub 退貨…](images/l5_03_eval_traffic.jpg)

智慧手錶、耳機退貨、PROD-001 保固、USB-C Hub 退貨…

![最後一題列出 Agent 能力。注意：音訊類政策回答「15 天內任何理由全額退款」，與工具資料不完全一致](images/l5_04_eval_traffic_end.jpg)

最後一題列出 Agent 能力。注意：音訊類政策回答「15 天內任何理由全額退款」，與工具資料不完全一致

## Step 4：隨需評估結果

![run eval](images/l5_05_run_eval.jpg)

| 指標 | 分數 |
|---|---|
| GoalSuccessRate | 0.86 |
| Correctness | 0.88 |
| 評估 Session 數 | 9（各 2 筆評估錯誤） |

分數未達 1.0，呼應前面觀察到的回答偏差：工具資料正確，模型轉述時仍可能出錯。

上表是 2026-11-01 以舊版指令 `agentcore run eval` 取得的分數。1.3.0 的指令如下，`--agent` 要給部署後的 Runtime ID：

```bash
RUNTIME_ID=$(aws bedrock-agentcore-control list-agent-runtimes \
  --query "agentRuntimes[?starts_with(agentRuntimeName, 'CustomerSupport')].agentRuntimeId | [0]" --output text)

agentcore eval ondemand evaluate \
  --agent "$RUNTIME_ID" \
  --evaluators Builtin.GoalSuccessRate Builtin.Correctness Builtin.Faithfulness Builtin.Conciseness \
  --lookback-days 1
```

## Step 4b：提供標準答案再評分（1.3.0 實測通過：Correct）

- 問「Do you remember my name?」並找出該次的 Trace ID
- 不給參考答案時，評審看不到答案來自記憶，可能把正確回答判成幻覺
- 以 `--trace-id` 指定 Trace、`--ground-truth` 給預期回答，再評一次 Correctness
- 完整指令在 scripts/lab5.sh 的 Step 5

## Step 5：評估歷史與線上評估日誌

![Step 5：評估歷史與線上評估日誌](images/l5_06_evals_history_logs.jpg)

- 截圖為舊版的 `agentcore evals history` 與 `agentcore logs evals`
- 1.3.0 沒有單一的評估歷史指令：把隨需評估的 `--json` 輸出存檔，再用 jq 整理
- 線上評估日誌：先用 `agentcore eval online-eval list --json` 查出設定 ID，再 `agentcore eval online-eval logs --id "$OE_ID" --since 30m`
- 暫停／恢復：`agentcore eval online-eval pause|resume --id "$OE_ID"`
- 現行工作坊另示範在 CloudWatch Omni 檢視分數，並請 Omni AI 助理建立評估分數告警（本 repo 未實作）


---

[← 回到 README](../README.md)
