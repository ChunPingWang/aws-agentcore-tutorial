#!/usr/bin/env bash
# Lab 5：觀測（Traces／Logs）與 AgentCore Evaluations（線上評估＋隨需評估）
# CloudWatch Omni 的網頁與 IDE 操作（工作坊 Lab 5 的 Omni 部分）需在瀏覽器進行，不在本腳本內。
source "$(dirname "$0")/lib.sh"
cd "$PROJECT"

step "觀測：Traces 與 Logs"
agentcore traces runtime list --limit 10 || true
agentcore logs runtime --name CustomerSupport --since 1h --level error || true

step "Step 1–2：建立並部署線上評估"
grep -q '"QualityMonitor"' agentcore/agentcore.json || \
  agentcore add online-eval --name QualityMonitor --agent CustomerSupport \
    --evaluators Builtin.GoalSuccessRate Builtin.Correctness Builtin.ToolSelectionAccuracy Builtin.Conciseness \
    --sampling-rate 100 --enable-on-create true
agentcore deploy --yes
status

step "Step 3：產生測試互動"
TOKEN=$(token)
SESSION_EVAL=$(uuid)
for q in "What can you tell me about the Smart Watch? What's the price and warranty?" \
         "I bought headphones last week but they're not working. What's the return policy for audio products?" \
         "Check the warranty status for product PROD-001" \
         "I want to return my USB-C Hub. What's the policy, and can you check if it's still under warranty?" \
         "What kind of support can you provide? List your capabilities."; do
  invoke "$q" --session-id "$SESSION_EVAL" --bearer-token "$TOKEN"
done

step "Step 4：隨需評估（等待 Trace 索引約數分鐘）"
sleep 300
# ondemand evaluate 要的是部署後的 Runtime ID，不是專案內的名稱
RUNTIME_ID=$(aws bedrock-agentcore-control list-agent-runtimes \
  --query "agentRuntimes[?starts_with(agentRuntimeName, 'CustomerSupport')].agentRuntimeId | [0]" --output text)
echo "Runtime ID: $RUNTIME_ID"
agentcore eval ondemand evaluate --agent "$RUNTIME_ID" \
  --evaluators Builtin.GoalSuccessRate Builtin.Correctness Builtin.Faithfulness Builtin.Conciseness \
  --lookback-days 1 --json > "$PROJECT_PARENT/eval-run.json"
# 每條 Trace 每個評估器各一筆分數；先看各評估器的平均，再看得 0 分的評語
echo "--- 評估器摘要 ---"
jq -r '[.. | objects | select(.evaluatorId)] | group_by(.evaluatorId)[]
  | "\(.[0].evaluatorId) n=\(length) avg=\((map(.value)|add/length*100|round)/100)"' "$PROJECT_PARENT/eval-run.json"
echo "--- 得 0 分的評語（節錄）---"
jq -r '.. | objects | select(.evaluatorId and .value == 0) | "\(.evaluatorId): \(.explanation // "" | .[0:200])"' \
  "$PROJECT_PARENT/eval-run.json"

step "Step 5：提供標準答案（ground truth）再評一次 Correctness"
SESSION_MEM=$(uuid)
invoke "Do you remember my name?" --session-id "$SESSION_MEM" --bearer-token "$TOKEN"
TRACE_MEM=""
for _ in $(seq 1 24); do
  TRACE_MEM=$(agentcore traces runtime list --name CustomerSupport --since 30m | grep "$SESSION_MEM" | awk '{print $1}' | head -1 || true)
  [ -n "$TRACE_MEM" ] && break
  sleep 15
done
echo "session: $SESSION_MEM / trace: ${TRACE_MEM:-（未找到）}"
if [ -n "$TRACE_MEM" ]; then
  GT=$(jq -nc --arg s "$SESSION_MEM" --arg t "$TRACE_MEM" \
    '[{context: {spanContext: {sessionId: $s, traceId: $t}}, expectedResponse: {text: "The customer'\''s name is Sarah."}}]')
  for _ in $(seq 1 20); do
    agentcore eval ondemand evaluate --agent "$RUNTIME_ID" --evaluators Builtin.Correctness \
      --trace-id "$TRACE_MEM" --lookback-days 1 --ground-truth "$GT" > "$PROJECT_PARENT/eval-gt.json" 2>&1 && break
    echo "Span 尚未索引，15 秒後重試…"; sleep 15
  done
  jq '.results[] | {value, label, explanation}' "$PROJECT_PARENT/eval-gt.json" || cat "$PROJECT_PARENT/eval-gt.json"
fi

step "Step 7：線上評估日誌"
OE_ID=$(agentcore eval online-eval list --json \
  | jq -r '.onlineEvaluationConfigs[] | select(.onlineEvaluationConfigName | contains("QualityMonitor")) | .onlineEvaluationConfigId')
echo "Online eval ID: $OE_ID"
# 線上評估在 session 閒置結束（約 15 分鐘）後才評分，剛跑完通常是空的；稍後再執行這一行即可
agentcore eval online-eval logs --id "$OE_ID" --since 60m | sed -E 's/^[^ ]+ +//' \
  | jq -r 'select(.attributes) | .attributes | [."gen_ai.evaluation.name", ."gen_ai.evaluation.score.value"] | @tsv' \
  | awk -F'\t' '{n[$1]++; s[$1]+=$2} END {for (k in n) printf "%s n=%d avg=%.2f\n", k, n[k], s[k]/n[k]}' \
  || true
