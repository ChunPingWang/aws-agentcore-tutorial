# Lab 1｜建立 Agent 原型並部署

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）執行並通過。「預期輸出」取自實測紀錄 [`logs/lab1.log`](logs/lab1.log)、[`logs/lab1-local.log`](logs/lab1-local.log)。各步驟最後的「畫面參考」是 2026-11-01 以 CLI `0.30.0` 拍攝的截圖，畫面上的指令可能不同，**請以文字中的指令為準**。

## 目標

做完這個 Lab，你會有一個跑在 **AgentCore Runtime** 上的客服 Agent：

- 用 AgentCore CLI 建立空專案，自己寫 Agent 程式（兩個本地工具：退貨政策、商品查詢）
- 先在 CloudShell 本機測試，再部署到 AWS
- 用 `agentcore invoke` 從雲端呼叫它

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 15 分鐘（實測部署約 7 分鐘，含第一次 CDK bootstrap） |
| 前置條件 | 已完成[前置準備](00-prerequisites.md)：`agentcore --version` 顯示 `1.3.0`，且 Sonnet 4.5 為 `AUTHORIZED / AVAILABLE` |
| 一鍵執行 | `./scripts/lab1.sh`（Step 1–3、6–7）、`./scripts/lab1-local.sh`（Step 4–5） |
| 會產生的 AWS 資源 | CDKToolkit 堆疊（第一次部署時）、`AgentCore-CustomerSupport-default` 堆疊（IAM 角色＋Runtime） |

> 💡 想看懂每個指令，就照下面的步驟手動打；想先看到結果，可以直接執行一鍵腳本，再回頭對照。兩種做法結果相同。

---

## Step 1：建立空專案並加入 Python Runtime

**做什麼**：建立名為 `CustomerSupport` 的專案，並在裡面註冊一個 Python Runtime。

**為什麼**：`agentcore create --template empty` 只建立專案骨架，不會產生任何程式碼；`agentcore add runtime` 只在設定檔登記「這裡有一個 Runtime」。程式要在 Step 3 自己寫，這樣每個檔案你都知道它在做什麼。

```bash
source ~/.agentcore-env              # 新開的終端機都要先執行
cd /tmp/workshop                     # CloudShell 家目錄只有 1 GB，專案放 /tmp/workshop
agentcore create --name CustomerSupport --template empty
cd CustomerSupport
agentcore add runtime --name CustomerSupport --language python --platform-version V2
```

**預期輸出**（節錄）：

```
✓ creating project tree
✓ installing CDK dependencies with npm
✓ initializing git repository
created empty project 'CustomerSupport' in ./CustomerSupport. it has no agents or other resources yet.
...
✓ updating project spec file at '/tmp/workshop/CustomerSupport/agentcore/agentcore.json'
added runtime "CustomerSupport" (Python, HTTP)
```

> 💡 **補充說明**
> - 專案與 Runtime 都叫 `CustomerSupport`，後面的路徑 `app/CustomerSupport/` 與參數 `--runtime CustomerSupport` 才對得上。
> - `--platform-version V2` 以快照啟動 Runtime，冷啟動快；代價是每次變更 Runtime 的部署要多花幾分鐘。

<details><summary>畫面參考（0.30.0）</summary>

![agentcore create 建立專案](images/l1_01_create.jpg)

</details>

---

## Step 2：認識專案結構

**做什麼**：看一下剛產生的檔案。

**為什麼**：之後每個 Lab 都在這兩個位置動手：`agentcore/agentcore.json`（宣告要哪些 AWS 資源）與 `app/CustomerSupport/`（Agent 程式碼）。

```bash
find . -path ./agentcore/cdk -prune -o -path ./.git -prune -o -type f -print | sort
cat agentcore/agentcore.json
```

**預期結構**：

```
CustomerSupport/
├── agentcore/
│   ├── agentcore.json      # 專案設定：runtimes、memories、gateways… 所有資源的單一來源
│   ├── aws-targets.json    # 部署目標（第一次 deploy 時自動填入帳號與區域）
│   └── cdk/                # CLI 用來部署的 CDK 專案（不要另外全域安裝 aws-cdk）
└── app/
    └── CustomerSupport/
        ├── README.md       # Runtime 契約：程式要提供什麼
        └── AGENTS.md       # 同樣的內容，寫給 coding agent 看
```

> 💡 **補充說明**：注意這裡**沒有** `main.py`、沒有相依套件、沒有模型設定。每個 `agentcore add …` 指令都會修改 `agentcore.json`，`agentcore deploy` 再把它變成 AWS 資源。

<details><summary>畫面參考（0.30.0）</summary>

![專案結構](images/l1_02_tree.jpg)
![agentcore.json](images/l1_03_agentcore_json.jpg)

</details>

---

## Step 3：寫入相依套件、模型設定與 Agent 程式

**做什麼**：放入三個檔案：`pyproject.toml`（相依套件）、`model/load.py`（模型）、`main.py`（Agent 本體）。

**為什麼**：這三個檔案就是一個 Agent 的全部。檔案內容取自工作坊，已放在本 repo 的 `labs/lab1/`，直接複製即可。

```bash
T=~/tutorial/labs/lab1               # 本 repo clone 的位置
mkdir -p app/CustomerSupport/model
touch app/CustomerSupport/model/__init__.py
cp $T/pyproject.toml       app/CustomerSupport/pyproject.toml
cp $T/main.py              app/CustomerSupport/main.py
cp $T/load_sonnet45.py     app/CustomerSupport/model/load.py   # 帳號已開通 Sonnet 5.5 改用 $T/load.py
cp $T/sse.jq               sse.jq                              # 把串流回應還原成文字，Step 5 起使用
```

驗證三個檔案：

```bash
python3 -c "import ast; s=open('app/CustomerSupport/main.py', encoding='utf-8').read(); ast.parse(s); assert '@app.entrypoint' in s; print('OK: main.py parses')"
python3 -c "import ast; s=open('app/CustomerSupport/model/load.py', encoding='utf-8').read(); ast.parse(s); assert 'def load_model' in s; print('OK: load.py parses')"
grep -q 'bedrock-agentcore' app/CustomerSupport/pyproject.toml && echo 'OK: pyproject.toml'
grep -o 'model_id="[^"]*"' app/CustomerSupport/model/load.py
```

**預期輸出**：

```
OK: main.py parses
OK: load.py parses
OK: pyproject.toml
model_id="us.anthropic.claude-sonnet-4-5-20250929-v1:0"
```

> 💡 **補充說明：main.py 怎麼運作**
>
> ```python
> @tool
> def get_return_policy(product_category: str) -> str:
>     """Get return policy information for a specific product category."""
>     ...
>
> tools = [get_return_policy, get_product_info]
>
> @app.entrypoint
> async def invoke(payload, context):
>     agent = get_or_create_agent()
>     stream = agent.stream_async(payload.get("prompt"))
>     async for event in stream:
>         if "data" in event and isinstance(event["data"], str):
>             yield event["data"]
> ```
>
> - **`@tool`**：一般的 Python 函式加上它就是工具。docstring 會變成給模型看的說明，模型依說明決定要不要呼叫。
> - **`@app.entrypoint`**：`BedrockAgentCoreApp` 把這個函式包成 HTTP 端點；`payload.get("prompt")` 對應 `--payload '{"prompt": "…"}'`。
> - **`yield`**：一段一段串流回傳，前端可以邊收邊顯示（Lab 6 會看到）。
> - **pyproject.toml**：`bedrock-agentcore` 提供 Runtime 伺服器；`aws-opentelemetry-distro` 也是必要的，少了它 Runtime 無法啟動，Lab 5 的 Trace 也靠它。

<details><summary>畫面參考（0.30.0）</summary>

![寫入程式並驗證](images/l1_04_code_verify.jpg)

</details>

---

## Step 4：啟動本機開發伺服器

**做什麼**：在 CloudShell 本機執行 Agent。

**為什麼**：部署一次要好幾分鐘；本機測試可以秒級來回修改（存檔會自動重新載入）。

工作坊的做法是開**兩個終端機**。CloudShell 右上方點 `+` 可以再開一個終端機分頁。

**終端機 1**（啟動伺服器，保持開著）：

```bash
source ~/.agentcore-env
cd /tmp/workshop/CustomerSupport
agentcore dev
```

**預期輸出**（最後一行，埠號可能是 8080 或 8081）：

```
[CustomerSupport] INFO:     Application startup complete.
[CustomerSupport] Agent 'CustomerSupport' is running on port 8081.
```

> 💡 **補充說明**：埠號以你畫面最後一行為準。8080 被占用時會自動改用下一個。

<details><summary>畫面參考（0.30.0）</summary>

![agentcore dev](images/l1_05_dev_tui.jpg)

</details>

---

## Step 5：本機測試兩個工具

**做什麼**：從第二個終端機送問題給本機的 Agent，看它會不會選對工具。

**終端機 2**（把 `8081` 換成 Step 4 的埠號）：

```bash
source ~/.agentcore-env
cd /tmp/workshop/CustomerSupport
PORT=8081
ask() { agentcore invoke --local --runtime CustomerSupport --port $PORT \
          --payload "$(jq -nc --arg p "$1" '{prompt: $p}')" --json | jq -r -f sse.jq; }

ask "What is the return policy for electronics?"
ask "Tell me about the Wireless Headphones (PROD-001)"
ask "I bought a Smart Watch (PROD-002) and want to return it. What is the return policy?"
ask "Search for common Bluetooth headphone troubleshooting tips"
```

**預期結果**（實測）：

| 問句 | 終端機 1 顯示的工具呼叫 | 回答重點 |
|---|---|---|
| return policy for electronics | `Tool #1: get_return_policy` | 30 天、需原包裝、全額退款 |
| Wireless Headphones (PROD-001) | `Tool #2: get_product_info` | $79.99、audio、保固 12 個月 |
| Smart Watch… return policy | `Tool #3: get_product_info` → `Tool #4: get_return_policy` | 先查出類別是 electronics，再查政策 |
| Bluetooth troubleshooting tips | （無） | 表示沒有疑難排解工具，建議聯絡技術支援 |

測完回到終端機 1 按 `Ctrl+C` 關閉伺服器。

> 💡 **補充說明**
> - 第三題可以看到模型**自己決定**先查商品、再查政策，這就是 Agent 與一般聊天機器人的差別。
> - 第四題答不出來是刻意的：這時 Agent 只有兩個本地工具，沒有網路搜尋。Lab 3 會經 Gateway 加上。
> - 不想開兩個終端機，可以執行 `./scripts/lab1-local.sh`，它會在背景啟動 `agentcore dev`、送出這四題，再列出工具呼叫。完整輸出見 [`logs/lab1-local.log`](logs/lab1-local.log)。

<details><summary>畫面參考（0.30.0）</summary>

![退貨政策](images/l1_19_dev_return_policy.jpg)
![商品查詢](images/l1_20_dev_product.jpg)
![多工具](images/l1_22_dev_multitool.jpg)

舊版 Lab 1 有網路搜尋（Exa MCP），所以當時第四題答得出來；現行版本移到 Lab 3。

![舊版網搜](images/l1_21_dev_websearch.jpg)

</details>

---

## Step 6：部署到 AWS

**做什麼**：把 Agent 部署到 AgentCore Runtime。

**為什麼**：CLI 會用 uv 安裝相依套件、連同程式碼打包，再以 CDK 產生 CloudFormation，建立 IAM 角色與 Runtime。沒有 Dockerfile 時是「直接程式碼部署」，不需要建容器。

```bash
cd /tmp/workshop/CustomerSupport
agentcore deploy --yes
```

**預期輸出**（約 5–7 分鐘）：

```
✓ created default deployment target: account ************, region us-east-1 (agentcore/aws-targets.json)
✓ verifying AWS account ************
✓ synthesizing CloudFormation templates
✓ checking deployed workload build modes
✓ enabling CloudWatch Transaction Search
✓ skipping Transaction Search: ... Updates are not allowed while the current status is PENDING
✓ bootstrapping aws://************/us-east-1
✓ deploying AgentCore-CustomerSupport-default (usually takes a few minutes)
deployed project 'CustomerSupport' to target 'default'
```

> 💡 **補充說明**
> - `bootstrapping` 只有這個帳號＋區域第一次部署時會出現，會建立 `CDKToolkit` 堆疊（清理時記得刪除，見[清理](08-cleanup-and-findings.md)）。
> - `skipping Transaction Search … PENDING` 是正常的：前置準備已經開啟，狀態還在生效中。
> - **不要**把 `agentcore deploy` 接管線（例如 `| tail`），進度會被吃掉，看起來像卡住。

<details><summary>畫面參考（0.30.0）</summary>

![deploy 開始](images/l1_08_deploy_start.jpg)
![CDK bootstrap](images/l1_09_cdk_bootstrap.jpg)
![部署進度](images/l1_10_deploy_progress.jpg)
![部署完成](images/l1_11_deploy_complete.jpg)

</details>

---

## Step 7：確認部署狀態並從雲端呼叫

**做什麼**：確認 Runtime 已部署，然後呼叫雲端上的 Agent（不是本機）。

```bash
agentcore status --json | jq -r '.resources[] | "\(.resourceType) \(.name): \(.deploymentState)"'
agentcore invoke --runtime CustomerSupport --payload '{"prompt": "What can you do?"}' --json | jq -r -f sse.jq
```

**預期輸出**：

```
runtime CustomerSupport: deployed
Hello! I'm here to help you with your e-commerce questions. Here's what I can assist you with:

## My Capabilities:

**🔍 Product Information**
- Search for products by name, ID, or keywords
...
**📋 Return Policies**
- Look up return policy information for different product categories
...
```

> 💡 **補充說明**
> - 不加 `--json` 的 `agentcore status` 會開啟互動式瀏覽器（方向鍵瀏覽、`Ctrl+C` 離開），不適合寫在腳本裡。
> - `--runtime` 一定要給，問句一定要放在 JSON `--payload` 裡。
> - 主控台 **Amazon Bedrock AgentCore → Agents** 可以看到 `CustomerSupport_default_CustomerSupport`。

<details><summary>畫面參考（0.30.0）</summary>

![status READY](images/l1_12_status_ready.jpg)

</details>

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| `agentcore: command not found` | 新開的終端機沒有載入環境 | `source ~/.agentcore-env` |
| `./scripts/lab1.sh: Permission denied` | 舊版 repo 的腳本沒有執行權限 | `git pull` 或 `chmod +x scripts/*.sh` |
| 呼叫模型時 `AccessDeniedException`（ConverseStream） | 新帳號尚未送出 Anthropic 使用案例表單，或該模型未開通 | 在 Bedrock 主控台送出表單；用 `aws bedrock get-foundation-model-availability --model-id anthropic.claude-sonnet-4-5-20250929-v1:0` 確認為 `AUTHORIZED / AVAILABLE`；Sonnet 5.5 未開通就用 `load_sonnet45.py` |
| `Your account is currently being verified` | 新帳號第一次呼叫模型的驗證 | 等 15–60 分鐘再試 |
| `error: too many arguments for 'invoke'` | 把問句直接當參數 | 改用 `--payload '{"prompt": "…"}'` |
| `agentcore dev &` 丟到背景後日誌是空的 | `agentcore dev` 需要終端機，背景執行會被暫停 | 照 Step 4 開兩個終端機，或用 `scripts/lab1-local.sh` |
| `interactive mode requires a TTY` | `agentcore status`、`memory list` 等沒加 `--json` | 加上 `--json` 再用 `jq` 解析 |
| deploy 好像卡住 | 接了管線，或 Platform V2 正在建立快照 | 不要接管線；V2 部署 5–7 分鐘是正常的 |

<details><summary>畫面參考（0.30.0）：模型存取問題</summary>

![AccessDenied](images/l1_06_dev_access_denied.jpg)
![use case 提示](images/l1_07_bedrock_usecase_banner.jpg)
![模型可用性](images/l1_15_model_availability.jpg)
![Sonnet 5.5 頁面](images/l1_17_sonnet55_page.jpg)
![改用 Sonnet 4.5](images/l1_18_switch_model.jpg)
![切換模型前後](images/l1_16_model_test.jpg)

</details>

---

## 清理

Lab 2–7 都會沿用這個 Runtime，**做完 Lab 1 先不要刪**。全部做完後依[清理與總結](08-cleanup-and-findings.md)刪除。

只做 Lab 1 就要停下時：

```bash
cd /tmp/workshop/CustomerSupport
agentcore remove all --yes && agentcore deploy --yes     # 刪除 Runtime 與 IAM 角色
```

---

[← 回到 README](../README.md)・[下一步：Lab 2 長期記憶 →](02-lab2-memory.md)
