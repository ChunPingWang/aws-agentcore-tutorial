#!/usr/bin/env bash
# Lab 1：建立 Agent 原型並部署到 AgentCore Runtime
source "$(dirname "$0")/lib.sh"

step "Step 1：建立空專案並加入 Python Runtime"
cd "$PROJECT_PARENT"
[ -d CustomerSupport ] || agentcore create --name CustomerSupport --template empty
cd "$PROJECT"
[ -d app/CustomerSupport ] || agentcore add runtime --name CustomerSupport --language python --platform-version V2

step "Step 3：寫入相依套件、模型設定與 Agent"
mkdir -p app/CustomerSupport/model
touch app/CustomerSupport/model/__init__.py
cp "$LABS/lab1/pyproject.toml" app/CustomerSupport/pyproject.toml
cp "$LABS/lab1/main.py"        app/CustomerSupport/main.py
cp "$LABS/lab1/sse.jq"         sse.jq
# 工作坊使用 Sonnet 5.5（labs/lab1/load.py）；帳號尚未開通 5.5 時，
# 預設 MODEL=sonnet45 改用 Sonnet 4.5。帳號已開通請用 MODEL=sonnet55。
if [ "${MODEL:-sonnet45}" = "sonnet45" ]; then
  cp "$LABS/lab1/load_sonnet45.py" app/CustomerSupport/model/load.py
else
  cp "$LABS/lab1/load.py" app/CustomerSupport/model/load.py
fi
python3 -c "import ast; s=open('app/CustomerSupport/main.py', encoding='utf-8').read(); ast.parse(s); assert '@app.entrypoint' in s; print('OK: main.py parses')"
python3 -c "import ast; s=open('app/CustomerSupport/model/load.py', encoding='utf-8').read(); ast.parse(s); assert 'def load_model' in s; print('OK: load.py parses')"
grep -q 'bedrock-agentcore' app/CustomerSupport/pyproject.toml
grep -o 'model_id="[^"]*"' app/CustomerSupport/model/load.py

step "Step 4–5：本機測試（需兩個終端機，請手動執行）"
cat <<'MSG'
終端機 1：cd "$PROJECT" && agentcore dev        # 記下最後一行印出的埠號
終端機 2：agentcore invoke --local --runtime CustomerSupport --port <埠號> \
            --payload '{"prompt": "What is the return policy for electronics?"}' --json | jq -r -f sse.jq
MSG

step "Step 6：部署到 AWS"
agentcore deploy --yes
status
invoke "What can you do?"
