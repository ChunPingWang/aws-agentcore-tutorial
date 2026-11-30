# 前置準備

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ⚠️ **版本說明**：本頁的指令與程式碼已更新為現行工作坊（AgentCore CLI `1.3.0`，2026-11-30 比對）。截圖攝於 2026-11-01 以 CLI `0.30.0` 實測，畫面上的指令與輸出可能與現行版本不同；1.3.0 版指令尚未重新實測。

- CloudShell 工具鏈（Node.js 22、uv、jq、AgentCore CLI 1.3.0）
- 前置 CloudFormation 堆疊（Cognito、Lambda、SSM）
- Transaction Search 與 X-Ray 索引
- CloudWatch Omni（Lab 5 使用）

對應腳本：[`scripts/00-setup-cloudshell.sh`](../scripts/00-setup-cloudshell.sh)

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

## Step 8：設定 CloudWatch Omni（現行工作坊新增，本次未實測）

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
