# Amazon Bedrock AgentCore 實戰驗證：Lab 1–7 Step by Step

在全新 AWS 帳號上，逐步實作 AWS 官方工作坊 [Getting started with Amazon Bedrock AgentCore](https://catalog.workshops.aws/agentcore-getting-started/en-US) 的 Lab 1–7。
每一步都附**實際操作截圖**與說明，並把所有指令整理成**可重跑的腳本**。

- 實測日期：2026-11-30，以現行工作坊（AgentCore CLI `@aws/agentcore@1.3.0`）在全新帳號**從頭到尾重跑 Lab 1–7 全部通過**，完整輸出見 [`docs/logs/`](docs/logs/)
- 首次實測：2026-11-01（當時的工作坊版本，CLI `0.30.0`；截圖與簡報來自這一次）
- 區域：`us-east-1`（工作坊也支援 `us-west-2`）
- 執行環境：AWS CloudShell（不需在自己電腦安裝任何東西）
- 工具：AgentCore CLI、Strands Agents、jq
- 模型：Claude Sonnet 4.5（原工作坊使用 Sonnet 5.5，見[差異說明](#相對工作坊的差異)）

> ✅ **版本說明**：`labs/`、`scripts/` 與文件中的指令已於 2026-11-30 以 CLI 1.3.0 實際執行驗證，每個步驟都附上實測的預期輸出。**截圖與簡報仍是 2026-11-01 以 0.30.0 拍攝**，畫面上的指令與現行版本不同，請以文字中的指令為準。詳見[版本更新紀錄](#版本更新紀錄)。
>
> 截圖與日誌中的 AWS 帳號 ID 已遮蔽。每次實驗結束後都已刪除所有會計費的資源（見[清理](docs/08-cleanup-and-findings.md)）。

📊 **簡報**：[`docs/AgentCore實戰_Lab1-7_StepByStep.pptx`](docs/AgentCore實戰_Lab1-7_StepByStep.pptx)（82 頁，內容為 CLI 0.30.0 版）

![最終架構](docs/images/architecture.jpg)

---

## 目錄與驗證結果

| Lab | 主題 | AgentCore 服務 | 1.3.0 實測結果（2026-11-30） | 文件 | 腳本 |
|---|---|---|---|---|---|
| 前置 | CloudShell 工具鏈、前置堆疊、Transaction Search | — | ✅ 完成（CLI 開啟 Transaction Search 需先加日誌資源政策） | [00-prerequisites.md](docs/00-prerequisites.md) | `00-setup-cloudshell.sh` |
| 1 | 建立 Agent 原型：兩個本地工具，本機測試後部署到雲端 | CLI、Runtime | ✅ 本機 4 題工具呼叫正確、雲端部署成功 | [01-lab1-prototype.md](docs/01-lab1-prototype.md) | `lab1.sh`、`lab1-local.sh` |
| 2 | 長期記憶（語義＋摘要），跨 Session 記得客戶 | Memory | ✅ 新 Session 記得 Sarah 三項事實；Alex 查不到 | [02-lab2-memory.md](docs/02-lab2-memory.md) | `lab2.sh` |
| 3 | 以 Gateway 提供既有 Lambda 與受管 Web Search | Gateway | ✅ 保固查詢正確；Web Search 經 Gateway 呼叫 | [03-lab3-gateway.md](docs/03-lab3-gateway.md) | `lab3.sh` |
| 4 | Cognito JWT 保護 Runtime 與 Gateway | Identity | ✅ REST API 無 Token → 401、假 Token → 403 | [04-lab4-security-observability.md](docs/04-lab4-security-observability.md) | `lab4-user-token.sh`、`lab4.sh` |
| 5 | Trace／Logs、線上評估＋隨需評估 | Observability、Evaluations | ✅ Correctness 0.89、GoalSuccess 1.00；標準答案評為 Correct | [05-lab5-evaluations.md](docs/05-lab5-evaluations.md) | `lab5.sh` |
| 6 | 聊天前端（瀏覽器直呼 REST API） | Runtime REST API | ✅ 以 curl 呼叫同一 API，Session 延續 | [06-lab6-frontend.md](docs/06-lab6-frontend.md) | `lab6.sh` |
| 7 | Cedar Policy：退款上限、理由條件 | Policy | ✅ $50 核准、$500 擋下（denied by default）、「changed my mind」擋下 | [07-lab7-policy.md](docs/07-lab7-policy.md) | `lab7.sh` |
| 清理 | 移除資源、實測發現、導入建議 | — | ✅ 殘留檢查為空（另需清 CDK 資產桶與日誌） | [08-cleanup-and-findings.md](docs/08-cleanup-and-findings.md) | `99-cleanup.sh`、`99-cleanup-account.sh` |
| 8–10 | Harness、Optimization／A/B 測試、Web Search Policy | Harness、Evaluations、Policy | 未實作（僅概覽） | [09-lab8-10-overview.md](docs/09-lab8-10-overview.md) | — |

整趟實測（前置到清理）約 2 小時，其中大半是等待部署：Runtime 使用 Platform V2，每次變更 Runtime 的部署約 5–7 分鐘。

### 初學者導讀：七個 Lab 在蓋什麼

把它想成「幫一家電商建一位 AI 客服」，每個 Lab 補上一塊正式上線需要的能力：

| Lab | 解決的問題 | 一句話理解 |
|---|---|---|
| 1 Runtime | Agent 要在哪裡跑？ | 把你的 Python 程式交給 AWS 代管，不用管伺服器 |
| 2 Memory | 客戶下次來還記得他嗎？ | 對話後自動整理出「事實」，換了 session 也查得到 |
| 3 Gateway | 公司既有系統怎麼給 Agent 用？ | 把 Lambda、API 包成工具，Agent 連上就能呼叫 |
| 4 Identity | 誰可以用？是誰在用？ | 用 Cognito 的 JWT 驗證身分，沒有通行證就進不來 |
| 5 Observability／Evaluations | Agent 表現好不好？ | 每次對話都留下 Trace，再由評估器自動打分 |
| 6 前端 | 客戶怎麼跟它聊天？ | 網頁直接呼叫 Runtime 的 REST API，邊收邊顯示 |
| 7 Policy | 怎麼防止 Agent 做錯事？ | 在 Gateway 用 Cedar 規則把關，模型說了也不算 |

每份 Lab 文件都是同一個格式：**目標 → Step 1…N（做什麼／為什麼／指令／預期輸出）→ 常見錯誤 → 清理**。照著步驟手動打一次指令，就能理解每個環節；想先看結果，也可以直接執行對應的 `scripts/labN.sh`（腳本就是文件步驟的合集），再到 [`docs/logs/`](docs/logs/) 對照實測輸出。

---

## 快速開始（AWS CloudShell）

### 0. 前置條件

1. 一個實驗用的 AWS 帳號，以及具管理權限的 IAM 使用者（**不要用 Root**）。以該使用者登入主控台，區域切到 **美國東部（維吉尼亞北部）us-east-1**，開啟 CloudShell。
2. 新帳號第一次使用 Claude 模型，需在 Bedrock 主控台送出 **Anthropic 使用案例表單**。可用下面指令確認，看到 `AUTHORIZED  AVAILABLE` 就可以：
   ```bash
   aws bedrock get-foundation-model-availability --model-id anthropic.claude-sonnet-4-5-20250929-v1:0 \
     --query '[authorizationStatus,entitlementAvailability]' --output text
   ```
3. 部署前置堆疊（Cognito、兩支 Lambda、SSM 參數），堆疊名稱 `agentcore-workshop-prereqs`。可按工作坊 *Prerequisites → Part 3* 的 Launch Stack，或照 [前置準備](docs/00-prerequisites.md#step-4部署前置堆疊) 用 CLI 建立。
4. 開啟 CloudWatch **Transaction Search**。用 CLI 開啟時要先加 CloudWatch Logs 資源政策，否則會出現 `AccessDeniedException`，指令見[前置準備](docs/00-prerequisites.md#step-5開啟-cloudwatch-transaction-search)。
5. （選用）工作坊 *Prerequisites → Part 5* 的 **CloudWatch Omni**。本 repo 以 CLI 驗證 Lab 5，沒有使用 Omni。

### 1. 安裝工具鏈

```bash
git clone https://github.com/ChunPingWang/aws-agentcore-tutorial.git ~/tutorial
cd ~/tutorial
./scripts/00-setup-cloudshell.sh      # Node 22、uv、jq、AgentCore CLI 1.3.0；路徑改到 /tmp/workshop
source ~/.agentcore-env               # 每開一個新的 CloudShell 終端機都要執行一次
```

> 工作坊釘選 CLI `1.3.0`：不要執行 `agentcore update` 或升級到 `latest`。要用 `us-west-2` 時以 `WORKSHOP_REGION=us-west-2 ./scripts/00-setup-cloudshell.sh` 執行。
>
> CloudShell 家目錄只有約 1 GB，因此專案與快取放在 `/tmp/workshop`。CloudShell 重新啟動後 `/tmp` 會清空，需要重新執行上面兩行。
>
> 只保留**一個**開著 CloudShell 的瀏覽器分頁；在其他主控台分頁打開 CloudShell 面板，會把工作階段搶走。

### 2. 依序執行各 Lab

```bash
./scripts/lab1.sh                 # 預設 MODEL=sonnet45；帳號已開通 5.5 可用 MODEL=sonnet55
./scripts/lab1-local.sh           # （選用）Lab 1 的本機測試：agentcore dev + invoke --local
./scripts/lab2.sh                 # 內含等待記憶擷取 2 分鐘
./scripts/lab3.sh                 # 這一版 Gateway 尚無驗證，做完請接著做 Lab 4
./scripts/lab4-user-token.sh      # 建立 Cognito 測試使用者並取得 Token（含測試密碼，請本人執行）
./scripts/lab4.sh
./scripts/lab5.sh                 # 內含等待 Trace 索引 5 分鐘
./scripts/lab6.sh
./scripts/lab7.sh
```

- 實測各 Lab 耗時：Lab 1 約 7 分鐘（含第一次 CDK bootstrap）、Lab 2 約 10 分鐘、Lab 3 約 9 分鐘、Lab 4 約 13 分鐘、Lab 5 約 11 分鐘、Lab 6 約 1 分鐘、Lab 7 約 10 分鐘。
- Access Token 1 小時到期。`lab4-user-token.sh` 會一併保存 Refresh Token，`lib.sh` 的 `token()` 在快到期時自動換新，不必重新執行。
- Lab 1 的本機測試也可以照工作坊手動做：一個終端機跑 `agentcore dev`，另一個用 `agentcore invoke --local --runtime CustomerSupport --port <埠號> --payload '{"prompt": "…"}' --json | jq -r -f sse.jq`。
- 各腳本以 `lib.sh` 的 `invoke "問句" [參數…]` 包裝 1.3.0 的呼叫方式（`--runtime`、JSON `--payload`、以 `sse.jq` 還原串流回應）。
- 想保留完整輸出可用 `script -q -e -c ./scripts/lab1.sh lab1.log`，本 repo 的 [`docs/logs/`](docs/logs/) 就是這樣錄下的。

### 3. 清理

```bash
./scripts/99-cleanup.sh                               # AgentCore 資源＋前置堆疊
DELETE_CDK_BOOTSTRAP=true ./scripts/99-cleanup.sh     # 一併刪除 CDKToolkit（帳號不再用 CDK 時）
./scripts/99-cleanup-account.sh                       # CDK 資產桶、工作坊日誌群組（堆疊刪除後仍會留下）
DISABLE_TRANSACTION_SEARCH=true ./scripts/99-cleanup-account.sh   # 另外把 Transaction Search 還原為 X-Ray 預設
```

`99-cleanup.sh` 會依序執行：

1. `agentcore remove all --yes` + `agentcore deploy --yes`
2. 刪除前置堆疊
3. 殘留檢查

`99-cleanup.sh` 不會刪除 CloudWatch 日誌群組與 CDK 的資產桶（以 Retain 保留），請接著執行 `99-cleanup-account.sh`。若建立過 CloudWatch Omni 的 space 或 Lab 9 的 A/B 測試角色，也需依工作坊 Summary 手動刪除。

---

## 相對工作坊的差異

| 項目 | 工作坊預設 | 本次實測 | 原因 |
|---|---|---|---|
| 執行環境 | Workshop Studio Code Editor | AWS CloudShell | 自行建立帳號 |
| 模型 | `global.anthropic.claude-sonnet-5-5` | `us.anthropic.claude-sonnet-4-5-20250929-v1:0` | 新帳號送出 use case 後，Sonnet 5.5 仍為 `NOT_AVAILABLE` |
| Lab 6 前端 | Code Editor 埠轉發開瀏覽器 | 以 curl 呼叫同一個 REST API 驗證；UI 用同一份 `index.html` 本機渲染示意 | CloudShell 無法把 8501 埠開給瀏覽器 |
| Cognito 測試使用者 | 學員自行建立 | 由帳號擁有者本人執行 `lab4-user-token.sh` | 密碼與 Token 由本人處理 |
| Lab 7 測試方式 | Lab 6 的聊天頁 | `agentcore invoke` 送出相同問句 | 沿用 CLI 驗證 |
| Lab 5 的 CloudWatch Omni | 以 Omni 網頁檢視遙測 | 以 CLI（`traces`、`logs`、`eval`）驗證 | 避免額外的 IAM 角色與帳號層級設定；Omni 只是檢視介面 |
| Lab 7 Bonus（Policy Guardrails）、Lab 8–10 | 有 | 未實作 | 實測後才加入工作坊，見 [Lab 8–10 概覽](docs/09-lab8-10-overview.md) |

---

## 版本更新紀錄

**2026-11-30（第二次）以 CLI 1.3.0 完整重測**，依實測結果修正：

| 項目 | 修正前 | 修正後 |
|---|---|---|
| 腳本執行權限 | `scripts/*.sh` 在 git 中是 644，`./scripts/…` 出現 `Permission denied` | 全部改為 755 |
| Transaction Search（CLI） | 只寫 `update-indexing-rule` | 補上 CloudWatch Logs 資源政策與 `update-trace-segment-destination` |
| Lab 1 本機測試 | 只有手動說明 | 新增 `lab1-local.sh`（`setsid script` 讓 `agentcore dev` 在背景正常運作） |
| Token 到期 | 1 小時後要重新執行 `lab4-user-token.sh` | 保存 Refresh Token，`token()` 自動換新 |
| `lab4.sh` | 找不到 Token 時自動執行含密碼的腳本 | 改為停止並提示由本人執行 |
| Lab 4「不帶 Token」 | 只測 CLI（其實是 CLI 本機擋下） | 加測 REST API：無 Token 401、假 Token 403 |
| Lab 3／Lab 7 日誌檢查 | 印出整段 OpenTelemetry JSON | 只統計工具名稱與 Policy 拒絕原因 |
| Lab 5 評估輸出 | 逐行印出 70 多筆分數 | 各評估器平均＋得 0 分的評語；線上評估日誌加摘要 |
| Lab 6 輸出 | SSE 原始串流（一字一行） | 以 `sse.jq` 還原，第一題附原始格式對照 |
| Lab 7 $500 測試 | 沒給理由，Agent 只追問、沒呼叫工具，看不到 Policy 效果 | 加上「帶理由再試 $500」 |
| 實測紀錄 | 只有 0.30.0 的截圖 | 新增 [`docs/logs/`](docs/logs/)：每個 Lab 的完整文字輸出 |
| 文件格式 | 以截圖為主、指令散在條列文字，部分步驟仍是 0.30.0 的流程 | 統一為「目標 → Step（做什麼／為什麼／指令／預期輸出）→ 常見錯誤 → 清理」；觀測步驟移到 Lab 5；舊截圖收進各步驟的「畫面參考」 |

**2026-11-30（第一次）依現行工作坊（CLI 1.3.0）更新指令**，主要變更：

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
| 8 | （1.3.0）用 CLI 開啟 Transaction Search，在新帳號會因缺少日誌資源政策而 `AccessDeniedException` | 先 `put-resource-policy`，或改用主控台開啟 |
| 9 | （1.3.0）`agentcore invoke` 不帶 Token 的錯誤是 CLI 本機檢查，不代表伺服器有擋 | 驗證安全設定時直接打 REST API，確認 401／403 |
| 10 | （1.3.0）LLM 評估器看不到注入的長期記憶，把正確的記憶回答判為「捏造」（Correctness 0） | 讀評語再下結論；需要精準時提供標準答案（ground truth） |
| 11 | （1.3.0）Policy 測試若 Agent 先追問、沒呼叫工具，Policy 根本不會被觸發 | 測試問句要帶齊參數，並從日誌確認 `Denied: … policy enforcement` |
| 12 | （1.3.0）`get_product_info` 只支援關鍵字，問「有哪些商品」答不出來 | 工具設計要涵蓋常見問法，例如加一個列出商品的工具 |
| 13 | （1.3.0）線上評估要等 session 結束才評分，剛產生流量時查詢是空的 | 等 15–30 分鐘再看，或改用隨需評估立即檢查 |

---

## 檔案結構

```
.
├── README.md
├── docs/
│   ├── 00-prerequisites.md … 08-cleanup-and-findings.md   # Step by Step 文件
│   ├── 09-lab8-10-overview.md                              # Lab 8–10 概覽（未實作）
│   ├── logs/                                               # 2026-11-30 以 CLI 1.3.0 實測的完整輸出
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
    ├── lab1-local.sh             # Lab 1 本機測試（agentcore dev + invoke --local）
    ├── lab4-user-token.sh        # 建立 Cognito 測試使用者、保存 Access／Refresh Token（請本人執行）
    ├── 99-cleanup.sh             # AgentCore 資源、前置堆疊、（選用）CDKToolkit
    └── 99-cleanup-account.sh     # CDK 資產桶、日誌群組、（選用）Transaction Search
```

## 免責聲明

本 repo 是個人學習紀錄。程式碼取自 AWS 工作坊，著作權歸原作者所有。測試帳密僅供實驗，正式環境請使用 Authorization Code + PKCE 等正式驗證流程與最小權限 IAM。
