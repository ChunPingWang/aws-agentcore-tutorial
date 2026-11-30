# 前置準備

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁指令已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）重新執行並通過，完整輸出見 [`logs/00-setup.log`](logs/00-setup.log)。下方截圖仍是 2026-11-01 以 CLI `0.30.0` 拍攝，畫面上的指令可能不同，**請以文字中的指令與「1.3.0 實測結果」一節為準**。

- CloudShell 工具鏈（Node.js 22、uv、jq、AgentCore CLI 1.3.0）
- 前置 CloudFormation 堆疊（Cognito、Lambda、SSM）
- Transaction Search 與 X-Ray 索引
- CloudWatch Omni（Lab 5 使用）

對應腳本：[`scripts/00-setup-cloudshell.sh`](../scripts/00-setup-cloudshell.sh)

## ✅ 1.3.0 實測結果（2026-11-30）

在全新帳號、以具管理權限的 IAM 使用者開啟 CloudShell（us-east-1），依序執行：

```bash
# 1. 取得教材（實測時 scripts/*.sh 沒有執行權限，已在 repo 修正；舊 clone 請先 chmod）
git clone https://github.com/ChunPingWang/aws-agentcore-tutorial.git ~/tutorial
cd ~/tutorial && chmod +x scripts/*.sh

# 2. 前置堆疊（與工作坊 Part 3 的 Launch Stack 按鈕相同，改用 CLI 建立）
aws cloudformation create-stack --stack-name agentcore-workshop-prereqs \
  --template-url https://ws-assets-prod-iad-r-iad-ed304a55c2ca1aee.s3.us-east-1.amazonaws.com/c770f35f-90a9-4e02-8985-4ef912bddb77/prereqs.yaml \
  --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM
aws cloudformation wait stack-create-complete --stack-name agentcore-workshop-prereqs

# 3. 工具鏈
./scripts/00-setup-cloudshell.sh
source ~/.agentcore-env          # 每開一個新的 CloudShell 分頁都要執行一次
```

| 檢查項目 | 預期 | 實測 |
|---|---|---|
| 前置堆疊 | `CREATE_COMPLETE`，建立 SSM 參數 | ✅ 約 2 分鐘，10 個 `/app/customersupport/agentcore/*` 參數（含 Lab 7 的 `refund_lambda_arn`） |
| 工具鏈 | Node 22、uv、jq、AgentCore CLI `1.3.0` | ✅ `v22.23.5`、`uv 0.13.10`、`jq-1.8.1`、`1.3.0` |
| Transaction Search（CLI） | 目的地改為 CloudWatch Logs | ⚠️ 需先加 CloudWatch Logs 資源政策，見下方 |
| 模型存取 | Sonnet 4.5 可用 | ✅ `AUTHORIZED / AVAILABLE`；Sonnet 5.5 的 agreement 為 `NOT_AVAILABLE` |

### 以 CLI 開啟 Transaction Search（實測踩到的坑）

工作坊 Part 4 的 Option B 只寫了 `update-indexing-rule`。在全新帳號直接執行 `aws xray update-trace-segment-destination --destination CloudWatchLogs` 會失敗：

```
AccessDeniedException: XRay does not have permission to call PutLogEvents on the aws/spans Log Group.
```

原因是 X-Ray 需要寫入 `aws/spans` 日誌群組的權限。主控台的 Option A 會自動處理；用 CLI 時要先加資源政策：

```bash
ACCT=$(aws sts get-caller-identity --query Account --output text)
REGION=${AWS_REGION:-us-east-1}
aws logs put-resource-policy --policy-name TransactionSearchXRayAccess --policy-document "{
  \"Version\": \"2012-10-17\",
  \"Statement\": [{
    \"Sid\": \"TransactionSearchXRayAccess\", \"Effect\": \"Allow\",
    \"Principal\": {\"Service\": \"xray.amazonaws.com\"}, \"Action\": \"logs:PutLogEvents\",
    \"Resource\": [\"arn:aws:logs:$REGION:$ACCT:log-group:aws/spans:*\",
                   \"arn:aws:logs:$REGION:$ACCT:log-group:/aws/application-signals/data:*\"],
    \"Condition\": {\"ArnLike\": {\"aws:SourceArn\": \"arn:aws:xray:$REGION:$ACCT:*\"},
                    \"StringEquals\": {\"aws:SourceAccount\": \"$ACCT\"}}}]}"
aws xray update-trace-segment-destination --destination CloudWatchLogs   # → CloudWatchLogs PENDING
aws xray update-indexing-rule --name Default --rule '{"Probabilistic": {"DesiredSamplingPercentage": 100}}'
```

狀態會先顯示 `PENDING`，幾分鐘後變成 `ACTIVE`。之後第一次 `agentcore deploy` 印出 `skipping Transaction Search … PENDING` 是正常的。

> 💡 **初學者重點**
> - **為什麼用 CloudShell？** 它已經登入你的 AWS 身分、內建 AWS CLI 與 Python，不用在自己電腦設定金鑰。缺點是家目錄只有 1 GB、`/tmp` 重新連線後可能被清空，所以腳本把專案放在 `/tmp/workshop`。
> - **前置堆疊是什麼？** 工作坊預先準備的「公司既有系統」：Cognito（登入）、兩支 Lambda（保固查詢、退款），以及存放它們 ID 的 SSM 參數。後面的 Lab 都從 SSM 讀取這些值。
> - **只保留一個 CloudShell 瀏覽器分頁。** 在其他主控台分頁打開 CloudShell 面板，會把同一個工作階段搶走（畫面出現 *Click inside the terminal window to reconnect*）。同一頁裡的多個終端機分頁（`+`）不受影響。

完整輸出：[`logs/00-setup.log`](logs/00-setup.log)


## Step 1：開啟 CloudShell 確認身分與工具

![Step 1：開啟 CloudShell 確認身分與工具](images/p00_cloudshell_env.jpg)

- 以 IAM 使用者 agentcore-lab 登入主控台，區域切到美國東部（維吉尼亞北部）；工作坊也支援 us-west-2，以 `WORKSHOP_REGION=us-west-2` 執行設定腳本即可
- aws sts get-caller-identity 確認不是 Root
- CloudShell 內建 Python 3.13、AWS CLI v2、git
- df 顯示家目錄只有約 1 GB → 專案與快取改放 /tmp/workshop

> ⚠️ **注意**：CloudShell 的 /tmp 不會永久保存，Session 結束後需重新執行 00-setup-cloudshell.sh。

## Step 2：執行 00-setup-cloudshell.sh

![Step 2：執行 00-setup-cloudshell.sh](images/p01_setup_done.jpg)

- 以 nvm 安裝 Node.js 22、安裝 uv
- npm i -g @aws/agentcore@1.3.0（工作坊釘選版本）
- 確認 jq 可用：各 Lab 用它組 `--payload` 與解析串流回應
- 寫入 ~/.agentcore-env（WORK、NVM、uv/npm 快取都指到 /tmp）
- 結束時印出版本與 EXIT=0

> 💡 **重點**：腳本位於 repo 的 scripts/00-setup-cloudshell.sh，可重複執行。

> ⚠️ **注意**：整個工作坊請停在 `1.3.0`。不要執行 `agentcore update`、`npm install -g @aws/agentcore@latest`，也請忽略 CLI 印出的「Update available」。

## Step 3：工作坊 Part 3：部署前置堆疊

![Step 3：工作坊 Part 3：部署前置堆疊](images/p02_ws_prereq_stack.jpg)

- 前置堆疊會建立：Cognito User Pool 與兩個 App Client
- Lambda：workshop-warranty-check（Lab 3）、workshop-process-refund（Lab 7）
- SSM 參數 /app/customersupport/agentcore/*：ARN、Client ID、Discovery URL
- 依所選區域點 Launch Stack

## Step 4：以快速建立部署 CloudFormation

![範本 URL 已帶入；堆疊名稱 agentcore-workshop-prereqs（與工作坊預設名稱相同）](images/p03_cfn_quickcreate.jpg)

範本 URL 已帶入；堆疊名稱 agentcore-workshop-prereqs（與工作坊預設名稱相同）

![參數保留預設值：使用者池、Machine Client、Web Client 名稱](images/p04_cfn_params.jpg)

參數保留預設值：使用者池、Machine Client、Web Client 名稱

## Step 5：確認 IAM 權限並等待 CREATE_COMPLETE

![勾選「我確認 CloudFormation 可能建立 IAM 資源」後建立堆疊](images/p05_cfn_ack.jpg)

勾選「我確認 CloudFormation 可能建立 IAM 資源」後建立堆疊

![約 2 分鐘後狀態變成 CREATE_COMPLETE](images/p06_cfn_in_progress.jpg)

約 2 分鐘後狀態變成 CREATE_COMPLETE

## Step 6：開啟 CloudWatch Transaction Search

![X-Ray 追蹤 → Transaction Search 尚未啟用](images/p07_txsearch_before.jpg)

X-Ray 追蹤 → Transaction Search 尚未啟用

![勾選以結構化日誌擷取 Span；AgentCore 的 Trace 依賴這個設定](images/p08_txsearch_enable.jpg)

勾選以結構化日誌擷取 Span；AgentCore 的 Trace 依賴這個設定

## Step 7：確認設定生效、索引比例 100%

![Transaction Search 已啟用](images/p09_txsearch_saved.jpg)

Transaction Search 已啟用

![aws xray get-indexing-rules：Default 規則 100%（實驗用，正式環境可調低以控制成本）](images/p10_xray_100.jpg)

aws xray get-indexing-rules：Default 規則 100%（實驗用，正式環境可調低以控制成本）

## Step 8：設定 CloudWatch Omni（選用；本 repo 以 CLI 驗證 Lab 5，未使用）

工作坊 Prerequisites → Part 5。Lab 5 的觀測畫面改以 CloudWatch Omni 為主，需要先建立 Omni 的 domain 與 space。

- 主控台 **Bedrock AgentCore → Observability**，點橫幅的 **Enable Observability** → **Enable**（一鍵啟用，建議）
- 或在 CloudWatch 總覽頁點 **Get started with Omni** 手動設定 domain 與 space
- 這一步會建立 IAM 服務角色，需以管理員角色操作

> ⚠️ **注意**：請在 Lab 5 送出遙測之前完成。Span 擷取啟用前到達的 Trace 不會被儲存，之後也不會出現在 space 裡。

## Step 9：上傳教材的 labs/ 與 scripts/

![Step 9：上傳教材的 labs/ 與 scripts/](images/p11_tutorial_uploaded.jpg)

- CloudShell「動作 → 上傳檔案」上傳 tutorial.tgz
- 解壓到 ~/tutorial：labs/lab1…lab7 為工作坊程式碼
- scripts/lab1.sh … lab7.sh 為每個 Lab 的完整指令
- labs/ 的程式碼取自現行工作坊頁面（2026-11-30 比對）

> ⚠️ **注意**：上傳不會覆寫同名檔案，重新上傳前先刪除舊檔。


---

[← 回到 README](../README.md)
