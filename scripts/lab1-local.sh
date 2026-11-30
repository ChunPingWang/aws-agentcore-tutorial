#!/usr/bin/env bash
# Lab 1 Step 4–5：本機測試（把工作坊的「兩個終端機」流程自動化）
#   1. 在背景啟動 agentcore dev：agentcore dev 需要終端機，直接 `&` 丟到背景會被暫停（SIGTTOU），
#      所以用 setsid + script 給它一個獨立的虛擬終端機，stdin 接 /dev/null
#   2. 從日誌讀出埠號，以 agentcore invoke --local 送出工作坊的四個問句
#   3. 印出 dev server 記錄的工具呼叫（Tool #N: ...），最後關閉 dev server
# 手動做法見 docs/01-lab1-prototype.md 的 Step 4–5。
source "$(dirname "$0")/lib.sh"
cd "$PROJECT"
DEV_LOG="${WORK:-/tmp}/agentcore-dev.log"

step "啟動 agentcore dev（背景）"
rm -f "$DEV_LOG"
(setsid script -q -f -c "agentcore dev" "$DEV_LOG" </dev/null >/dev/null 2>&1 &)
PORT=""
for _ in $(seq 1 60); do
  PORT=$(grep -ao 'running on port [0-9]*' "$DEV_LOG" 2>/dev/null | grep -o '[0-9]*$' | tail -1 || true)
  [ -n "$PORT" ] && break
  sleep 3
done
[ -n "$PORT" ] || { echo "dev server 沒有啟動，請看 $DEV_LOG"; exit 1; }
echo "dev server 埠號：$PORT"

step "以 agentcore invoke --local 測試"
for q in "What is the return policy for electronics?" \
         "Tell me about the Wireless Headphones (PROD-001)" \
         "I bought a Smart Watch (PROD-002) and want to return it. What is the return policy?" \
         "Search for common Bluetooth headphone troubleshooting tips"; do
  echo "### $q"
  agentcore invoke --local --runtime CustomerSupport --port "$PORT" \
    --payload "$(jq -nc --arg p "$q" '{prompt: $p}')" --json | jq -r -f "$SSE_JQ"
  echo
done

step "dev server 記錄的工具呼叫"
grep -ao 'Tool #[0-9]*: [A-Za-z_]*' "$DEV_LOG" || echo "（沒有工具呼叫）"

pkill -f "agentcore dev" || true
echo "dev server 已關閉"
