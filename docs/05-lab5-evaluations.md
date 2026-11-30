# Lab 5｜觀測與評估 Agent 品質

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ⚠️ **版本說明**：本頁的指令與程式碼已更新為現行工作坊（AgentCore CLI `1.3.0`，2026-11-30 比對）。截圖攝於 2026-11-01 以 CLI `0.30.0` 實測，畫面上的指令與輸出可能與現行版本不同；1.3.0 版指令尚未重新實測。

- 線上評估：持續抽樣打分數
- 隨需評估：針對一段時間的 Session 批次評分
- 現行工作坊的 Lab 5 名為「Observing Agent in CloudWatch Omni」，分三頁：Traces／Logs、Continuous evaluation、Inspect with Omni。Omni 的網頁與 IDE 操作本 repo 未實作

對應腳本：[`scripts/lab5.sh`](../scripts/lab5.sh)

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

## Step 4b：提供標準答案再評分（現行工作坊新增，本次未實測）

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
