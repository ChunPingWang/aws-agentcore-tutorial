# Lab 1｜建立 Agent 原型並部署

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁指令已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）重新執行並通過，完整輸出見 [`logs/lab1.log`](logs/lab1.log)、[`logs/lab1-local.log`](logs/lab1-local.log)。下方截圖仍是 2026-11-01 以 CLI `0.30.0` 拍攝，畫面上的指令可能不同，**請以文字中的指令與「1.3.0 實測結果」一節為準**。

- agentcore create（空專案）→ add runtime → 自己寫 Agent → agentcore dev 本機測試
- agentcore deploy → Runtime deployed
- 這一版的 Lab 1 沒有網路搜尋；網搜在 Lab 3 經 Gateway 加入

對應腳本：[`scripts/lab1.sh`](../scripts/lab1.sh)

## ✅ 1.3.0 實測結果（2026-11-30）

| 檢查項目 | 預期 | 實測 |
|---|---|---|
| `agentcore create` + `add runtime` | 建立空專案、註冊 Python Runtime | ✅ `added runtime "CustomerSupport" (Python, HTTP)` |
| 三個檔案驗證 | 兩行 `OK:` 加上模型 ID | ✅ `OK: main.py parses`、`OK: load.py parses` |
| 本機測試（`agentcore dev` + `invoke --local`） | 依問題呼叫對應工具 | ✅ 4 個問句共呼叫 4 次工具（見下表） |
| `agentcore deploy` | Runtime 變成 deployed | ✅ 約 7 分鐘（含第一次 CDK bootstrap） |
| 雲端呼叫 `What can you do?` | 說明自己能查商品與退貨政策 | ✅ |

本機測試時 dev server 記錄的工具呼叫（[`scripts/lab1-local.sh`](../scripts/lab1-local.sh) 自動化了工作坊的「兩個終端機」流程）：

| 問句 | 呼叫的工具 | 回答重點 |
|---|---|---|
| What is the return policy for electronics? | `get_return_policy` | 30 天、需原包裝、全額退款 |
| Tell me about the Wireless Headphones (PROD-001) | `get_product_info` | $79.99、audio、保固 12 個月 |
| I bought a Smart Watch (PROD-002)… return policy? | `get_product_info` → `get_return_policy` | 先查出類別是 electronics，再查政策 |
| Search for common Bluetooth headphone troubleshooting tips | （無） | 表示沒有疑難排解工具，建議聯絡技術支援 |

> 💡 **初學者重點**
> - **Runtime 是什麼？** 把你寫的 `main.py` 放到 AWS 管理的環境執行，你不用管伺服器、容器或擴充。`agentcore deploy` 背後用 CDK 產生 CloudFormation，建立 IAM 角色與 Runtime。
> - **`@tool` 就是工具。** 一般的 Python 函式加上 `@tool`，docstring 會變成給模型看的說明，模型依說明決定要不要呼叫。第三個問句可以看到模型自己決定「先查商品、再查政策」。
> - **為什麼最後一題答不出來？** 這時 Agent 只有兩個本地工具，沒有網路搜尋。這是刻意的，Lab 3 會加上。

> ⚠️ **實測踩到的坑**
> - 新開的 CloudShell 分頁要先 `source ~/.agentcore-env`，否則會出現 `agentcore: command not found`。
> - `agentcore dev` 需要真正的終端機：直接 `agentcore dev &` 丟到背景會被暫停，日誌是空的。手動測試請照工作坊開兩個終端機；要自動化請用 `scripts/lab1-local.sh`（以 `setsid script` 提供虛擬終端機）。
> - 部署訊息 `skipping Transaction Search … status is PENDING` 是正常的：前置步驟已開啟，CLI 就略過。
> - 這個帳號 Sonnet 5.5 的 `agreementAvailability` 仍是 `NOT_AVAILABLE`，所以預設使用 Sonnet 4.5（`MODEL=sonnet45`）。

完整輸出：[`logs/lab1.log`](logs/lab1.log)（部署）、[`logs/lab1-local.log`](logs/lab1-local.log)（本機測試）


## Step 1：agentcore create 建立專案

![Step 1：agentcore create 建立專案](images/l1_01_create.jpg)

- agentcore create --name CustomerSupport --template empty
- cd CustomerSupport && agentcore add runtime --name CustomerSupport --language python --platform-version V2
- 空專案不會產生任何程式碼：`add runtime` 只在 agentcore.json 註冊 Runtime，並在 app/CustomerSupport/ 寫入 README.md（Runtime 契約）
- 專案與 Runtime 都要叫 CustomerSupport，後面的路徑與 `--runtime` 參數才對得上
- Platform V2 以快照啟動，冷啟動快，但每次變更 Runtime 的部署會多花幾分鐘
- 不需撰寫 Dockerfile、ECR 或 IAM

## Step 2：專案結構與 agentcore.json

![app/CustomerSupport 是 Agent 程式碼；agentcore/ 放設定與 CDK 專案](images/l1_02_tree.jpg)

app/CustomerSupport 是 Agent 程式碼；agentcore/ 放設定與 CDK 專案

![agentcore.json：runtimes、memories、agentCoreGateways… 所有資源的單一來源](images/l1_03_agentcore_json.jpg)

agentcore.json：runtimes、memories、agentCoreGateways… 所有資源的單一來源

## Step 3：寫入 pyproject.toml、load.py 與 main.py

![Step 3：寫入 pyproject.toml、load.py 與 main.py](images/l1_04_code_verify.jpg)

- pyproject.toml：相依套件。`bedrock-agentcore` 提供 Runtime 伺服器；`aws-opentelemetry-distro` 也是必要的，少了它 Runtime 無法啟動
- main.py：@tool get_return_policy、get_product_info（兩個本地工具，沒有網搜）
- @app.entrypoint 以 stream_async 串流回應
- load.py：BedrockModel 固定模型 ID
- ast.parse 驗證語法，並確認 main.py 有 @app.entrypoint、load.py 有 load_model

> 💡 **重點**：程式碼在 repo 的 labs/lab1/，取自現行工作坊頁面；`load_sonnet45.py` 是本 repo 為未開通 Sonnet 5.5 的帳號準備的替代檔。

## main.py 重點：工具即 Python 函式

```
@tool
def get_return_policy(product_category: str) -> str:
    """Get return policy information for a
    specific product category."""
    category = product_category.lower()
    if category in RETURN_POLICIES:
        policy = RETURN_POLICIES[category]
        return f"Return policy for {category}: ..."

tools = [get_return_policy, get_product_info]

@app.entrypoint
async def invoke(payload, context):
    agent = get_or_create_agent()
    stream = agent.stream_async(payload.get("prompt"))
    async for event in stream:
        if "data" in event and isinstance(event["data"], str):
            yield event["data"]
```

**Strands 的設計**

- docstring 就是工具說明，模型據此決定何時呼叫
- Lab 3 起，Gateway 的 MCP Client 會直接加入這個工具清單
- BedrockAgentCoreApp 把函式包成 /invocations HTTP 端點
- 串流輸出讓前端可以邊收邊顯示

## Step 4：agentcore dev 本機啟動

![Step 4：agentcore dev 本機啟動](images/l1_05_dev_tui.jpg)

- 終端機 1：agentcore dev 啟動本機伺服器（偏好 8080，被占用時改用下一個埠，請看最後一行印出的埠號）
- 1.3.0 的 dev 只負責服務，不再提供輸入問題的 TUI；要從第二個終端機送請求
- 終端機 2：agentcore invoke --local --runtime CustomerSupport --port <埠號> --payload '{"prompt": "…"}' --json | jq -r -f sse.jq
- sse.jq 把串流回應（SSE）還原成純文字，repo 放在 labs/lab1/sse.jq
- 改程式碼會自動重新載入；離開用 Ctrl+C

## Step 5：第一次測試：AccessDeniedException

![Step 5：第一次測試：AccessDeniedException](images/l1_06_dev_access_denied.jpg)

- ConverseStream 呼叫 claude-sonnet-5-5 被拒
- 新帳號第一次使用 Anthropic 模型需先送出 use case 表單
- 這不是程式問題，是帳號層級的模型存取

> ⚠️ **注意**：新帳號請先在 Bedrock 模型目錄送出 Anthropic 使用案例表單（需由帳號擁有者填寫）。

## Step 6：送出 use case 表單並檢查模型可用性

![Bedrock 模型目錄頂端提示需提交 Anthropic 使用案例](images/l1_07_bedrock_usecase_banner.jpg)

Bedrock 模型目錄頂端提示需提交 Anthropic 使用案例

![get-foundation-model-availability：Sonnet 4.5 可用，Sonnet 5.5 仍為 NOT_AVAILABLE](images/l1_15_model_availability.jpg)

get-foundation-model-availability：Sonnet 4.5 可用，Sonnet 5.5 仍為 NOT_AVAILABLE

## Step 7：改用 Claude Sonnet 4.5

![Sonnet 5.5 模型頁：新帳號需要額外時間開通](images/l1_17_sonnet55_page.jpg)

Sonnet 5.5 模型頁：新帳號需要額外時間開通

![load.py 改為 us.anthropic.claude-sonnet-4-5-20250929-v1:0（repo 提供 load_sonnet45.py）](images/l1_18_switch_model.jpg)

load.py 改為 us.anthropic.claude-sonnet-4-5-20250929-v1:0（repo 提供 load_sonnet45.py）

## Step 8：本機測試本地工具

![退貨政策：呼叫 get_return_policy('electronics')，回答 30 天、需原包裝](images/l1_19_dev_return_policy.jpg)

退貨政策：呼叫 get_return_policy('electronics')，回答 30 天、需原包裝

![商品查詢：無線耳機 $79.99。注意：回答把類別寫成 Electronics，工具資料其實是 audio](images/l1_20_dev_product.jpg)

商品查詢：無線耳機 $79.99。注意：回答把類別寫成 Electronics，工具資料其實是 audio

## Step 9：本機測試多工具（網搜已移到 Lab 3）

![耳機疑難排解：透過 Exa MCP 搜尋網路資料後整理步驟](images/l1_21_dev_websearch.jpg)

舊版截圖：當時 Lab 1 透過 Exa MCP 搜尋。現行工作坊的 Lab 1 沒有網搜工具，同一個問題 Agent 會表示沒有對應工具，或只憑模型知識回答

![一句話同時問商品與退貨：Agent 依序呼叫兩個工具再彙整](images/l1_22_dev_multitool.jpg)

一句話同時問商品與退貨：Agent 依序呼叫兩個工具再彙整

## Step 10：agentcore deploy 與 CDK Bootstrap

![deploy 依序：驗證 → 同步 CDK 相依 → 合成 CloudFormation](images/l1_08_deploy_start.jpg)

deploy 依序：驗證 → 同步 CDK 相依 → 合成 CloudFormation

![帳號首次部署提示 CDK bootstrap，確認後建立 CDKToolkit](images/l1_09_cdk_bootstrap.jpg)

帳號首次部署提示 CDK bootstrap，確認後建立 CDKToolkit

## Step 11：部署進度與完成

![建立 IAM Role、Runtime 等資源](images/l1_10_deploy_progress.jpg)

建立 IAM Role、Runtime 等資源

![Deploy to AWS Complete](images/l1_11_deploy_complete.jpg)

Deploy to AWS Complete

> 實測發現：deploy 接 | tail 會把進度輸出吃掉，看起來像卡住；不要對 deploy 使用管線。

> 1.3.0 沒有 Dockerfile 時採「直接程式碼部署」：用 uv 安裝相依套件後連同程式碼打包，不建容器。

## Step 12：確認 Runtime 已部署並從雲端呼叫

![agentcore status：CustomerSupport Deployed - Runtime: READY](images/l1_12_status_ready.jpg)

agentcore status：CustomerSupport Deployed - Runtime: READY

![切換模型前雲端呼叫一樣被拒；切到 Sonnet 4.5 重新部署後即正常](images/l1_16_model_test.jpg)

切換模型前雲端呼叫一樣被拒；切到 Sonnet 4.5 重新部署後即正常

- 1.3.0 的 `agentcore status` 是互動式瀏覽器（Ctrl+C 離開）；腳本改用 `agentcore status --json | jq …`
- 呼叫方式：agentcore invoke --runtime CustomerSupport --payload '{"prompt": "What can you do?"}' --json | jq -r -f sse.jq
- 把問句直接當參數（`agentcore invoke "…"`）在 1.3.0 會報 `too many arguments`；`--runtime` 為必填


---

[← 回到 README](../README.md)
