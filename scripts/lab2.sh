#!/usr/bin/env bash
# Lab 2：加入 AgentCore Memory（SEMANTIC + SUMMARIZATION）
source "$(dirname "$0")/lib.sh"
cd "$PROJECT"
USER_HEADER="X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id"

step "Step 1：新增 Memory 資源"
grep -q '"SharedMemory"' agentcore/agentcore.json || \
  agentcore add memory --name SharedMemory --strategies SEMANTIC,SUMMARIZATION --event-expiry-duration 30

step "Step 2–3：記憶 Session Manager 與新版 main.py"
mkdir -p app/CustomerSupport/memory
touch app/CustomerSupport/memory/__init__.py
cp "$LABS/lab2/session.py" app/CustomerSupport/memory/session.py
cp "$LABS/lab2/main.py"    app/CustomerSupport/main.py

step "Step 4：允許自訂 User-Id Header"
python3 - <<'PY'
import json
p="agentcore/agentcore.json"; c=json.load(open(p))
for r in c["runtimes"]:
    if r["name"]=="CustomerSupport":
        h=r.setdefault("requestHeaderAllowlist",[])
        if "X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id" not in h:
            h.append("X-Amzn-Bedrock-AgentCore-Runtime-Custom-User-Id")
json.dump(c,open(p,"w"),indent=2)
PY

step "Step 5：部署"
agentcore deploy --yes
status

step "Step 6：跨 Session 記憶測試"
SESSION_A=$(uuid)
echo "--- Session A（Sarah 自我介紹）---"
invoke "My name is Sarah and I prefer email updates. I recently bought a Smart Watch." \
  --session-id "$SESSION_A" --header "$USER_HEADER: Sarah"
sleep 120   # 等長期記憶擷取完成
SESSION_B=$(uuid)
echo "--- Session B（全新 session，仍是 Sarah）---"
invoke "Do you know anything about me?" --session-id "$SESSION_B" --header "$USER_HEADER: Sarah"

echo "--- Sarah 的長期記憶（SEMANTIC）---"
MEMORY_ID=$(agentcore memory list --json | jq -r '.memories[] | select(.id | contains("SharedMemory")) | .id')
agentcore memory record list --id "$MEMORY_ID" --namespace "/users/Sarah/facts" --json \
  | jq -r '.memoryRecordSummaries[].content.text'

echo "--- 新使用者 Alex：不應取得 Sarah 的資料 ---"
SESSION_NEW_USER=$(uuid)
invoke "What did I just buy?" --session-id "$SESSION_NEW_USER" --header "$USER_HEADER: Alex"
