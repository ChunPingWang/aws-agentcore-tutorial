# 前置準備

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）執行並通過。「預期輸出」取自實測紀錄 [`logs/00-setup.log`](logs/00-setup.log)。各步驟最後的「畫面參考」是 2026-11-01 以 CLI `0.30.0` 拍攝的截圖，**請以文字中的指令為準**。

## 目標

在 AWS CloudShell 準備好所有 Lab 需要的東西：

- 確認身分與模型存取
- 取得本教材（`labs/` 程式碼與 `scripts/` 腳本）
- 部署工作坊的前置堆疊（Cognito、兩支 Lambda、SSM 參數）
- 開啟 CloudWatch Transaction Search（Lab 5 的 Trace 需要）
- 安裝 Node.js 22、uv、jq、AgentCore CLI `1.3.0`

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 10 分鐘 |
| 前置條件 | 一個實驗用 AWS 帳號，以及具管理權限的 IAM 使用者（**不要用 Root**） |
| 一鍵執行 | `./scripts/00-setup-cloudshell.sh`（只負責 Step 6 的工具鏈） |
| 會產生的 AWS 資源 | `agentcore-workshop-prereqs` 堆疊、CloudWatch Logs 資源政策、Transaction Search 設定 |

---

## Step 1：開啟 CloudShell 並確認身分

**做什麼**：以 IAM 使用者登入主控台，右上角區域切到 **美國東部（維吉尼亞北部）us-east-1**，點上方工具列的 CloudShell 圖示。

**為什麼**：CloudShell 已經以你的登入身分取得 AWS 權限，內建 AWS CLI、Python、git，不需要在自己電腦設定金鑰。

```bash
aws sts get-caller-identity --query Arn --output text
df -h ~ /tmp | tail -2
```

**預期輸出**：

```
arn:aws:iam::************:user/<你的 IAM 使用者>       ← 不能是 :root
/dev/loop0      974M   82M  825M  10% /home/cloudshell-user
overlay          16G  5.3G  9.6G  36% /
```

> 💡 **補充說明**
> - 家目錄只有約 1 GB，所以後面的專案與套件快取都放在 `/tmp/workshop`。`/tmp` 在 CloudShell 重新啟動後可能被清空，屆時重新執行 Step 6 即可。
> - **只保留一個**開著 CloudShell 的瀏覽器分頁。在其他主控台分頁打開 CloudShell 面板，會把工作階段搶走（畫面出現 *Click inside the terminal window to reconnect*）。同一頁裡用 `+` 開的多個終端機不受影響。
> - 要用 us-west-2 也可以，但所有 Lab 都要在同一個區域。

<details><summary>畫面參考（0.30.0）</summary>

![CloudShell 環境](images/p00_cloudshell_env.jpg)

</details>

---

## Step 2：取得本教材

**做什麼**：把本 repo clone 到 CloudShell 家目錄。

```bash
git clone https://github.com/ChunPingWang/aws-agentcore-tutorial.git ~/tutorial
cd ~/tutorial
ls labs scripts
```

**預期輸出**：

```
labs:
lab1  lab2  lab3  lab4  lab6  lab7

scripts:
00-setup-cloudshell.sh  99-cleanup-account.sh  99-cleanup.sh  lab1-local.sh  lab1.sh  lab2.sh ...
```

> 💡 **補充說明**：`labs/` 是取自工作坊的程式碼，`scripts/` 是每個 Lab 的完整指令。各 Lab 文件的步驟就是把腳本拆開來一步步說明。

<details><summary>畫面參考（0.30.0：當時以上傳壓縮檔的方式，現在改用 git clone）</summary>

![上傳教材](images/p11_tutorial_uploaded.jpg)

</details>

---

## Step 3：確認 Claude 模型可以使用

**做什麼**：確認帳號已能呼叫 Claude Sonnet 4.5。

**為什麼**：新帳號第一次使用 Anthropic 模型，要先在 Bedrock 主控台送出**使用案例表單**（由帳號擁有者填寫）。沒送出的話，Lab 1 呼叫模型時會出現 `AccessDeniedException`。

```bash
for m in anthropic.claude-sonnet-4-5-20250929-v1:0 anthropic.claude-sonnet-5-5; do
  echo "$m: $(aws bedrock get-foundation-model-availability --model-id $m \
    --query '[authorizationStatus,entitlementAvailability,agreementAvailability.status]' --output text)"
done
```

**預期輸出**（實測）：

```
anthropic.claude-sonnet-4-5-20250929-v1:0: AUTHORIZED   AVAILABLE   AVAILABLE
anthropic.claude-sonnet-5-5: AUTHORIZED   AVAILABLE   NOT_AVAILABLE
```

> 💡 **補充說明**：工作坊預設使用 Sonnet 5.5。實測帳號的 Sonnet 5.5 agreement 仍是 `NOT_AVAILABLE`，所以本教材預設改用 Sonnet 4.5（Lab 1 的 `load_sonnet45.py`）。你的帳號 5.5 三項都是 `AVAILABLE` 時，Lab 1 可以改用 `load.py`。

---

## Step 4：部署前置堆疊

**做什麼**：建立 CloudFormation 堆疊 `agentcore-workshop-prereqs`。

**為什麼**：它扮演「公司既有的系統」：

| 資源 | 用在 |
|---|---|
| Cognito User Pool 與兩個 App Client | Lab 4 的 JWT 驗證、Lab 6 的前端登入 |
| Lambda `workshop-warranty-check` | Lab 3 的保固查詢工具 |
| Lambda `workshop-process-refund` | Lab 7 的退款工具 |
| SSM 參數 `/app/customersupport/agentcore/*` | 存放上面資源的 ID 與 ARN，各 Lab 腳本從這裡讀取 |

```bash
aws cloudformation create-stack --stack-name agentcore-workshop-prereqs \
  --template-url https://ws-assets-prod-iad-r-iad-ed304a55c2ca1aee.s3.us-east-1.amazonaws.com/c770f35f-90a9-4e02-8985-4ef912bddb77/prereqs.yaml \
  --capabilities CAPABILITY_IAM CAPABILITY_NAMED_IAM
aws cloudformation wait stack-create-complete --stack-name agentcore-workshop-prereqs
aws cloudformation describe-stacks --stack-name agentcore-workshop-prereqs --query 'Stacks[0].StackStatus' --output text
aws ssm get-parameters-by-path --path /app/customersupport/agentcore/ --query 'Parameters[].Name' --output text | tr '\t' '\n'
```

**預期輸出**（約 2 分鐘）：

```
CREATE_COMPLETE
/app/customersupport/agentcore/client_id
/app/customersupport/agentcore/cognito_auth_scope
/app/customersupport/agentcore/cognito_auth_url
/app/customersupport/agentcore/cognito_discovery_url
/app/customersupport/agentcore/cognito_domain
/app/customersupport/agentcore/cognito_token_url
/app/customersupport/agentcore/pool_id
/app/customersupport/agentcore/refund_lambda_arn
/app/customersupport/agentcore/warranty_check_lambda_arn
/app/customersupport/agentcore/web_client_id
```

> 💡 **補充說明**：範本網址是工作坊 *Prerequisites → Part 3* 的 us-east-1「Launch Stack」按鈕所用的同一份。也可以按那個按鈕在主控台建立：參數保留預設值，勾選「我確認 CloudFormation 可能建立 IAM 資源」後建立。

<details><summary>畫面參考（0.30.0：主控台建立方式）</summary>

![工作坊前置堆疊](images/p02_ws_prereq_stack.jpg)
![快速建立](images/p03_cfn_quickcreate.jpg)
![參數](images/p04_cfn_params.jpg)
![確認 IAM](images/p05_cfn_ack.jpg)
![CREATE_COMPLETE](images/p06_cfn_in_progress.jpg)

</details>

---

## Step 5：開啟 CloudWatch Transaction Search

**做什麼**：讓 X-Ray 把 Trace 以結構化日誌寫入 CloudWatch，並 100% 建立索引。

**為什麼**：AgentCore 的觀測（Lab 5 的 `traces`、評估）都靠 Transaction Search 查詢 Trace。這是帳號層級、一次性的設定。

```bash
ACCT=$(aws sts get-caller-identity --query Account --output text)
REGION=${AWS_REGION:-us-east-1}

# 1. 允許 X-Ray 寫入 aws/spans 日誌群組（少了這步，下一行會 AccessDeniedException）
aws logs put-resource-policy --policy-name TransactionSearchXRayAccess --policy-document "{
  \"Version\": \"2012-10-17\",
  \"Statement\": [{
    \"Sid\": \"TransactionSearchXRayAccess\", \"Effect\": \"Allow\",
    \"Principal\": {\"Service\": \"xray.amazonaws.com\"}, \"Action\": \"logs:PutLogEvents\",
    \"Resource\": [\"arn:aws:logs:$REGION:$ACCT:log-group:aws/spans:*\",
                   \"arn:aws:logs:$REGION:$ACCT:log-group:/aws/application-signals/data:*\"],
    \"Condition\": {\"ArnLike\": {\"aws:SourceArn\": \"arn:aws:xray:$REGION:$ACCT:*\"},
                    \"StringEquals\": {\"aws:SourceAccount\": \"$ACCT\"}}}]}" \
  --query resourcePolicy.policyName --output text

# 2. Trace 改寫入 CloudWatch Logs
aws xray update-trace-segment-destination --destination CloudWatchLogs --output text

# 3. 索引比例 100%（實驗用；正式環境可調低以控制成本）
aws xray update-indexing-rule --name Default --rule '{"Probabilistic": {"DesiredSamplingPercentage": 100}}' --output text
```

**預期輸出**：

```
TransactionSearchXRayAccess
CloudWatchLogs  PENDING
INDEXINGRULE    2026-11-30T05:21:55+00:00       Default
PROBABILISTIC   100.0
```

幾分鐘後確認狀態變成 `ACTIVE`：

```bash
aws xray get-trace-segment-destination --output text      # CloudWatchLogs  ACTIVE
```

> 💡 **補充說明**
> - 工作坊 *Part 4* 的 Option B 只寫了第 3 行。在全新帳號直接執行第 2 行會失敗：`AccessDeniedException: XRay does not have permission to call PutLogEvents on the aws/spans Log Group`。主控台的 Option A（CloudWatch → Application Signals → Transaction Search → Enable）會自動處理權限。
> - Lab 1 第一次部署時印出 `skipping Transaction Search … PENDING` 是正常的。

<details><summary>畫面參考（0.30.0：主控台開啟方式）</summary>

![尚未啟用](images/p07_txsearch_before.jpg)
![勾選擷取 Span](images/p08_txsearch_enable.jpg)
![已啟用](images/p09_txsearch_saved.jpg)
![索引 100%](images/p10_xray_100.jpg)

</details>

---

## Step 6：安裝工具鏈

**做什麼**：安裝 Node.js 22（nvm）、uv、jq、AgentCore CLI `1.3.0`，並把環境變數寫入 `~/.agentcore-env`。

```bash
cd ~/tutorial
./scripts/00-setup-cloudshell.sh
source ~/.agentcore-env
```

**預期輸出**（最後的驗證段落）：

```
---- 驗證 ----
arn:aws:iam::************:user/<你的 IAM 使用者>
v22.23.5
uv 0.13.10 (x86_64-unknown-linux-gnu)
jq-1.8.1
1.3.0
```

> 💡 **補充說明**
> - 過程中的 `Profile not found` 與「global npm modules」提示都是正常的：腳本刻意不改 `~/.bashrc` 的 nvm 設定，而是寫入 `~/.agentcore-env`。
> - **每開一個新的 CloudShell 終端機，都要先執行 `source ~/.agentcore-env`**，否則會出現 `agentcore: command not found`。
> - 工作坊釘選 CLI `1.3.0`：不要執行 `agentcore update` 或 `npm install -g @aws/agentcore@latest`，也請忽略 *Update available* 提示。

<details><summary>畫面參考（0.30.0）</summary>

![setup 完成](images/p01_setup_done.jpg)

</details>

---

## Step 7（選用）：CloudWatch Omni

工作坊 *Prerequisites → Part 5* 會設定 CloudWatch Omni，作為 Lab 5 檢視遙測的網頁介面。**本教材以 CLI（`traces`、`logs`、`eval`）驗證 Lab 5，沒有使用 Omni**，可以跳過。

要使用的話，請在 Lab 5 送出遙測**之前**完成：主控台 **Bedrock AgentCore → Observability**，點橫幅的 **Enable Observability → Enable**。這會建立 IAM 服務角色與帳號層級設定，需以管理員操作；清理時要先刪 space 再刪 domain（`agentcore remove all` 不會處理）。

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| `./scripts/…: Permission denied` | 舊版 repo 的腳本沒有執行權限 | `git pull` 或 `chmod +x scripts/*.sh` |
| `update-trace-segment-destination` 回 `AccessDeniedException … aws/spans` | 缺少 CloudWatch Logs 資源政策 | 先執行 Step 5 的 `put-resource-policy` |
| `agentcore: command not found` | 新終端機沒有載入環境 | `source ~/.agentcore-env` |
| 終端機顯示 *Click inside the terminal window to reconnect* | 其他主控台分頁打開了 CloudShell 面板 | 關掉其他分頁的 CloudShell 面板，點終端機重新連線；執行中的指令通常不受影響 |
| 堆疊 `ROLLBACK_COMPLETE` | 通常是缺少 `CAPABILITY_NAMED_IAM` 或權限不足 | `aws cloudformation describe-stack-events --stack-name agentcore-workshop-prereqs` 查看原因，刪除後重建 |

---

## 清理

前置堆疊會被 Lab 3–7 使用，**全部做完後**再依[清理與總結](08-cleanup-and-findings.md)刪除。

---

[← 回到 README](../README.md)・[下一步：Lab 1 建立 Agent 原型 →](01-lab1-prototype.md)
