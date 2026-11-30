# Amazon Bedrock AgentCore 實戰驗證：Lab 1–7 Step by Step

在全新 AWS 帳號上，逐步實作 AWS 官方工作坊 [Getting started with Amazon Bedrock AgentCore](https://catalog.workshops.aws/agentcore-getting-started/en-US) 的 Lab 1–7。
每一步都附**實際操作截圖**與說明，並把所有指令整理成**可重跑的腳本**。

- 實測日期：2026-11-01（當時的工作坊版本，AgentCore CLI `0.30.0`）
- 內容更新：2026-11-30，指令與程式碼改為現行工作坊（AgentCore CLI `@aws/agentcore@1.3.0`）
- 區域：`us-east-1`（工作坊也支援 `us-west-2`）
- 工具：AgentCore CLI、Strands Agents、jq
- 模型：Claude Sonnet 4.5（原工作坊使用 Sonnet 5.5，見[差異說明](#相對工作坊的差異)）

> ⚠️ **版本說明**：工作坊在實測之後改版（CLI 0.30.0 → 1.3.0，Lab 由 7 個增為 10 個）。本 repo 的 `labs/`、`scripts/` 與文件中的指令已依現行版本更新，但**尚未以 1.3.0 重新實測**；截圖、實測結果與簡報仍是 2026-11-01 以 0.30.0 執行的紀錄，畫面上的指令與現行版本不同。詳見[版本更新紀錄](#版本更新紀錄)。
>
> 截圖中的 AWS 帳號 ID 已遮蔽。實驗結束後，已依工作坊 Clean Up 步驟刪除所有資源。

📊 **簡報**：[`docs/AgentCore實戰_Lab1-7_StepByStep.pptx`](docs/AgentCore實戰_Lab1-7_StepByStep.pptx)（82 頁，內容為 CLI 0.30.0 版）

![最終架構](docs/images/architecture.jpg)

---

## 目錄與驗證結果

| Lab | 主題 | AgentCore 服務 | 實測結果 | 文件 | 腳本 |
|---|---|---|---|---|---|
| 前置 | CloudShell 工具鏈、前置堆疊、Transaction Search、CloudWatch Omni | — | 完成 | [00-prerequisites.md](docs/00-prerequisites.md) | `00-setup-cloudshell.sh` |
| 1 | 建立 Agent 原型：兩個本地工具，部署到雲端 | CLI、Runtime | ✅ 通過（改用 Sonnet 4.5） | [01-lab1-prototype.md](docs/01-lab1-prototype.md) | `lab1.sh` |
| 2 | 長期記憶（語義＋摘要），跨 Session 記得客戶 | Memory | ✅ Sarah 被記住、Alex 隔離 | [02-lab2-memory.md](docs/02-lab2-memory.md) | `lab2.sh` |
| 3 | 以 Gateway 提供既有 Lambda 與受管 Web Search | Gateway | ✅ 保固查詢正確 | [03-lab3-gateway.md](docs/03-lab3-gateway.md) | `lab3.sh` |
| 4 | Cognito JWT 保護 Runtime 與 Gateway | Identity | ✅ 無 Token → 403 | [04-lab4-security-observability.md](docs/04-lab4-security-observability.md) | `lab4.sh`、`lab4-user-token.sh` |
| 5 | Trace／Logs、線上評估＋隨需評估 | Observability、Evaluations | ✅ Goal 0.86／Correctness 0.88 | [05-lab5-evaluations.md](docs/05-lab5-evaluations.md) | `lab5.sh` |
| 6 | Flask 聊天前端（瀏覽器直呼 REST API） | Runtime REST API | ✅ API 以 curl 實測 | [06-lab6-frontend.md](docs/06-lab6-frontend.md) | `lab6.sh` |
| 7 | Cedar Policy：退款上限、理由條件 | Policy | ✅ $50 核准、$500 阻擋 | [07-lab7-policy.md](docs/07-lab7-policy.md) | `lab7.sh` |
| 清理 | 移除資源、實測發現、導入建議 | — | 完成 | [08-cleanup-and-findings.md](docs/08-cleanup-and-findings.md) | `99-cleanup.sh` |
| 8–10 | Harness、Optimization／A/B 測試、Web Search Policy | Harness、Evaluations、Policy | 未實作（僅概覽） | [09-lab8-10-overview.md](docs/09-lab8-10-overview.md) | — |

「實測結果」欄是 2026-11-01 以 CLI 0.30.0 執行的結果。當時 Lab 1 含 Exa MCP 網搜、Lab 4 含 Trace／Logs，現行工作坊已分別移到 Lab 3 與 Lab 5。

---

## 快速開始（AWS CloudShell）

### 0. 前置條件

1. 一個實驗用的 AWS 帳號，以及具管理權限的 IAM 使用者（**不要用 Root**）。
2. 在 Bedrock 主控台送出 **Anthropic 使用案例表單**（新帳號第一次使用 Claude 模型需要）。
3. 依工作坊 *Prerequisites → Part 3* 以 CloudFormation 部署前置堆疊。它會建立 Cognito、兩支 Lambda 與 SSM 參數。本 repo 使用的堆疊名稱是 `agentcore-workshop-prereqs`。
4. 在 CloudWatch 開啟 **Transaction Search**。
5. 依工作坊 *Prerequisites → Part 5* 設定 **CloudWatch Omni**（Lab 5 使用，需在送出遙測前完成）。

### 1. 安裝工具鏈

```bash
git clone https://github.com/ChunPingWang/aws-agentcore-tutorial.git ~/tutorial
cd ~/tutorial
./scripts/00-setup-cloudshell.sh      # Node 22、uv、jq、AgentCore CLI 1.3.0；路徑改到 /tmp/workshop
source ~/.agentcore-env
```

> 工作坊釘選 CLI `1.3.0`：不要執行 `agentcore update` 或升級到 `latest`。要用 `us-west-2` 時以 `WORKSHOP_REGION=us-west-2 ./scripts/00-setup-cloudshell.sh` 執行。
>
> CloudShell 家目錄只有約 1 GB，因此專案與快取放在 `/tmp/workshop`。CloudShell 重新啟動後 `/tmp` 會清空，需要重新執行上面兩行。

### 2. 依序執行各 Lab

```bash
./scripts/lab1.sh                 # 預設 MODEL=sonnet45；帳號已開通 5.5 可用 MODEL=sonnet55
./scripts/lab2.sh
./scripts/lab3.sh
./scripts/lab4-user-token.sh      # 建立 Cognito 測試使用者並把 Token 寫入 $WORK/.token（請本人執行）
./scripts/lab4.sh
./scripts/lab5.sh
./scripts/lab6.sh
./scripts/lab7.sh
```

- Token 約 1 小時到期，到期後重新執行 `lab4-user-token.sh` 即可。
- Lab 1 的本機測試需要兩個終端機，請手動執行：一個跑 `agentcore dev`，另一個用 `agentcore invoke --local --runtime CustomerSupport --port <埠號> --payload '{"prompt": "…"}' --json | jq -r -f sse.jq` 送請求。
- 各腳本以 `lib.sh` 的 `invoke "問句" [參數…]` 包裝 1.3.0 的呼叫方式（`--runtime`、JSON `--payload`、以 `sse.jq` 還原串流回應）。

### 3. 清理

```bash
./scripts/99-cleanup.sh                               # AgentCore 資源＋前置堆疊
DELETE_CDK_BOOTSTRAP=true ./scripts/99-cleanup.sh     # 一併刪除 CDKToolkit（帳號不再用 CDK 時）
```

`99-cleanup.sh` 會依序執行：

1. `agentcore remove all --yes` + `agentcore deploy --yes`
2. 刪除前置堆疊
3. 殘留檢查

CloudWatch 日誌群組不會自動刪除，請確認後手動刪除。若建立過 CloudWatch Omni 的 space 或 Lab 9 的 A/B 測試角色，也需依工作坊 Summary 手動刪除。

---

## 相對工作坊的差異

| 項目 | 工作坊預設 | 本次實測 | 原因 |
|---|---|---|---|
| 執行環境 | Workshop Studio Code Editor | AWS CloudShell | 自行建立帳號 |
| 模型 | `global.anthropic.claude-sonnet-5-5` | `us.anthropic.claude-sonnet-4-5-20250929-v1:0` | 新帳號送出 use case 後，Sonnet 5.5 仍為 `NOT_AVAILABLE` |
| Lab 6 前端 | Code Editor 埠轉發開瀏覽器 | 以 curl 呼叫同一個 REST API 驗證；UI 用同一份 `index.html` 本機渲染示意 | CloudShell 無法把 8501 埠開給瀏覽器 |
| Cognito 測試使用者 | 學員自行建立 | 由帳號擁有者本人執行 `lab4-user-token.sh` | 密碼與 Token 由本人處理 |
| Lab 7 測試方式 | Lab 6 的聊天頁 | `agentcore invoke` 送出相同問句 | 沿用 CLI 驗證 |
| Lab 5 的 CloudWatch Omni、Lab 7 Bonus、Lab 8–10 | 有 | 未實作 | 實測後才加入工作坊，見 [Lab 8–10 概覽](docs/09-lab8-10-overview.md) |

---

## 版本更新紀錄

2026-11-30 依現行工作坊（CLI 1.3.0）更新，主要變更：

| 項目 | 0.30.0（實測時） | 1.3.0（現行） |
|---|---|---|
| 建立專案 | `agentcore create --framework Strands --model-provider Bedrock --memory none` | `agentcore create --template empty` ＋ `agentcore add runtime --language python --platform-version V2`，自己寫 `pyproject.toml`、`load.py`、`main.py` |
| 呼叫 Agent | `agentcore invoke "問句" --stream` | `agentcore invoke --runtime CustomerSupport --payload '{"prompt": …}' --json \| jq -r -f sse.jq` |
| 網路搜尋 | Lab 1 起使用 Exa MCP | Lab 3 起使用受管 Web Search connector（`add gateway-connector`），經 Gateway 提供 |
| Agent 快取 | 單一全域 Agent | 每組 `(session_id, user_id)` 一個 Agent |
| Gateway target | `--type lambda-function-arn --lambda-arn … --tool-schema-file …` | `--target-configuration file://…` |
| Gateway JWT | `--discovery-url`、`--allowed-clients` | `--authorizer-configuration '{"customJwtAuthorizer": …}'` |
| 部署前檢查 | `agentcore validate` | `agentcore build` |
| 觀測 | Lab 4：`traces list`、`logs` | Lab 5：`traces runtime list`、`logs runtime --name …`、CloudWatch Omni |
| 評估 | `run eval`、`evals history`、`logs evals` | `eval ondemand evaluate`、`eval online-eval logs --id …` |
| Policy | `CustomerSupportPolicyEngine`；Bonus 用 `--generate` | `SupportPolicyEngine`；Bonus 改為手寫 `--statement` |
| Lab 4 檔名 | `main_step3.py`、`client_step4.py`、`main_step4.py` | `main_runtime_jwt.py`、`client_gateway_jwt.py`、`main_gateway_jwt.py`（工作坊步驟編號已變，改用功能命名） |

---

## 實測發現

| # | 發現 | 建議 |
|---|---|---|
| 1 | 新帳號需先送 Anthropic use case；Sonnet 5.5 送出後仍未開通 | 提早送表單；`load.py` 保留可切換的模型 ID |
| 2 | `agentcore deploy` 接管線（`\| tail`）看不到進度，看起來像卡住 | deploy 不要接管線 |
| 3 | 主控台其他分頁開啟 CloudShell 面板會搶走同一個 Session（detached） | 只保留一個 CloudShell 分頁 |
| 4 | 模型轉述偶有偏差（耳機類別、音訊退貨條件） | 用線上評估持續監控；關鍵規則放 Policy |
| 5 | 沒有 Policy 時，$500 退款直接核准 | 金額與權限類規則一律放在 Gateway Policy |
| 6 | Lab 2 用自訂 User-Id Header 區隔記憶，這個 Header 可被偽造 | 正式環境以 JWT `sub` 作為 actor（Lab 4 的做法） |
| 7 | 工作坊在實測後改版，舊指令多數無法在新版 CLI 執行 | 釘選 CLI 版本；重跑前先比對工作坊現況 |

---

## 檔案結構

```
.
├── README.md
├── docs/
│   ├── 00-prerequisites.md … 08-cleanup-and-findings.md   # Step by Step 文件
│   ├── 09-lab8-10-overview.md                              # Lab 8–10 概覽（未實作）
│   ├── AgentCore實戰_Lab1-7_StepByStep.pptx               # 簡報（CLI 0.30.0 版）
│   └── images/                                             # 已遮蔽帳號 ID 的截圖（CLI 0.30.0 實測）
├── labs/                                                   # 現行工作坊程式碼（2026-11-30 取自工作坊頁面）
│   ├── lab1/  pyproject.toml、main.py、load.py（5.5）、load_sonnet45.py（4.5）、sse.jq
│   ├── lab2/  session.py、main.py
│   ├── lab3/  warranty_schema.json、client.py、main.py、lambda_index.py（參考）
│   ├── lab4/  main_runtime_jwt.py、client_gateway_jwt.py、main_gateway_jwt.py
│   ├── lab6/  frontend.py、index.html
│   └── lab7/  refund_schema.json
└── scripts/
    ├── lib.sh                    # 共用：路徑、ssm()、uuid()、token()、invoke()、status()、lambda_target()
    ├── 00-setup-cloudshell.sh
    ├── lab1.sh … lab7.sh
    ├── lab4-user-token.sh
    └── 99-cleanup.sh
```

## 免責聲明

本 repo 是個人學習紀錄。程式碼取自 AWS 工作坊，著作權歸原作者所有。測試帳密僅供實驗，正式環境請使用 Authorization Code + PKCE 等正式驗證流程與最小權限 IAM。
