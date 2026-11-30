# 清理與總結

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 執行並通過，最後的殘留檢查為空。「預期輸出」取自實測紀錄 [`logs/cleanup.log`](logs/cleanup.log)。各步驟最後的「畫面參考」是 2026-11-01 以 CLI `0.30.0` 拍攝，**請以文字中的指令為準**。

## 目標

刪除所有會計費的資源，讓帳號回到實驗前的狀態：

- AgentCore 資源（Runtime、Memory、Gateway、Identity、線上評估、Policy）
- 前置堆疊（Cognito、兩支 Lambda、IAM 角色、SSM 參數）
- CDKToolkit 堆疊與它留下的 S3 桶
- 工作坊產生的 CloudWatch 日誌群組
- （選用）Transaction Search 設定

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 15 分鐘（實測約 13 分鐘） |
| 一鍵執行 | `DELETE_CDK_BOOTSTRAP=true ./scripts/99-cleanup.sh` → `DISABLE_TRANSACTION_SEARCH=true ./scripts/99-cleanup-account.sh` |

> ⚠️ **確認後再刪**：CDKToolkit 與 Transaction Search 是**帳號層級**的。如果這個帳號還有其他 CDK 專案或服務在用，不要刪除它們（不加 `DELETE_CDK_BOOTSTRAP`、`DISABLE_TRANSACTION_SEARCH` 即可）。

---

## Step 1：移除 AgentCore 資源

**做什麼**：清空專案設定，再部署一次，讓 CloudFormation 依照「空的設定」刪除雲端資源。

```bash
source ~/.agentcore-env
cd /tmp/workshop/CustomerSupport
agentcore remove all --yes
agentcore deploy --yes
```

**預期輸出**（約 8 分鐘）：

```
removed all resources from project
resource(s) removed from project. Code within app/ directory is left behind.
✓ verifying AWS account ************
✓ synthesizing CloudFormation templates
✓ removing stack AgentCore-CustomerSupport-default
removed project 'CustomerSupport' from target 'default'
```

> 💡 **AgentCore 的清理是「宣告式」的**：`agentcore remove all` 只是把 `agentcore.json` 清空，接著 `agentcore deploy` 才真的刪除雲端資源。只執行第一行，雲端資源都還在。

<details><summary>畫面參考（0.30.0）</summary>

![remove all + deploy](images/c1_01_remove_all_deploy.jpg)

</details>

---

## Step 2：刪除前置堆疊

```bash
aws cloudformation delete-stack --stack-name agentcore-workshop-prereqs
aws cloudformation wait stack-delete-complete --stack-name agentcore-workshop-prereqs && echo "前置堆疊已刪除"
```

**預期輸出**：

```
前置堆疊已刪除
```

> 💡 Cognito User Pool（含 Lab 4 的測試使用者）、兩支 Lambda、IAM 角色與 SSM 參數會一併刪除。

<details><summary>畫面參考（0.30.0）</summary>

![前置堆疊刪除](images/c1_02_prereqs_deleted.jpg)

</details>

---

## Step 3：刪除 CDKToolkit 堆疊與資產桶

**做什麼**：刪除 Lab 1 第一次部署時建立的 CDKToolkit 堆疊，以及它保留下來的 S3 桶。

**為什麼**：CDK 的資產桶設定為 Retain，**刪除堆疊後桶仍在**，裡面的部署套件會持續產生儲存費用。

```bash
ACCT=$(aws sts get-caller-identity --query Account --output text)
B="cdk-hnb659fds-assets-${ACCT}-us-east-1"
python3 -c "import boto3,sys; boto3.resource('s3').Bucket(sys.argv[1]).object_versions.delete()" "$B"
aws cloudformation delete-stack --stack-name CDKToolkit
aws cloudformation wait stack-delete-complete --stack-name CDKToolkit
aws s3api delete-bucket --bucket "$B" && echo "已刪除 $B"
```

**預期輸出**：

```
已刪除 cdk-hnb659fds-assets-************-us-east-1
```

<details><summary>畫面參考（0.30.0）</summary>

![CDKToolkit 刪除](images/c1_03_cdktoolkit_deleted.jpg)

</details>

---

## Step 4：刪除工作坊的日誌群組

**做什麼**：刪除 Runtime、線上評估與兩支 Lambda 的日誌群組。

**為什麼**：日誌群組不屬於任何堆疊，刪了堆疊也還在，日誌儲存會持續計費。

```bash
for prefix in /aws/bedrock-agentcore/ /aws/lambda/workshop-; do
  for g in $(aws logs describe-log-groups --log-group-name-prefix "$prefix" --query 'logGroups[].logGroupName' --output text); do
    aws logs delete-log-group --log-group-name "$g" && echo "已刪除 $g"
  done
done
```

**預期輸出**：

```
已刪除 /aws/bedrock-agentcore/evaluations/results/CustomerSupport_default_QualityMonitor-XXXXXXXXXX
已刪除 /aws/bedrock-agentcore/runtimes/CustomerSupport_default_CustomerSupport-XXXXXXXXXX-DEFAULT
已刪除 /aws/lambda/workshop-process-refund
已刪除 /aws/lambda/workshop-warranty-check
```

<details><summary>畫面參考（0.30.0）</summary>

![日誌群組刪除](images/c1_05_log_groups_deleted.jpg)

</details>

---

## Step 5（選用）：還原 Transaction Search

**做什麼**：把 Trace 目的地改回 X-Ray、索引比例調回 1%，並刪除前置準備加的資源政策與日誌群組。

**為什麼**：Transaction Search 開著時，有 Span 流入就會產生擷取費用。帳號不再需要時可以還原。

```bash
aws xray update-trace-segment-destination --destination XRay --output text
aws xray update-indexing-rule --name Default --rule '{"Probabilistic": {"DesiredSamplingPercentage": 1}}' > /dev/null
aws logs delete-resource-policy --policy-name TransactionSearchXRayAccess && echo "已刪除資源政策"
aws logs delete-log-group --log-group-name aws/spans && echo "已刪除 aws/spans"
aws logs delete-log-group --log-group-name /aws/application-signals/data && echo "已刪除 /aws/application-signals/data"
```

**預期輸出**：

```
XRay    PENDING
已刪除資源政策
已刪除 aws/spans
已刪除 /aws/application-signals/data
```

> 💡 Step 3–5 都包含在 `./scripts/99-cleanup-account.sh` 裡（Step 3 的 CDKToolkit 堆疊則由 `DELETE_CDK_BOOTSTRAP=true ./scripts/99-cleanup.sh` 刪除）。

---

## Step 6：殘留檢查

**做什麼**：確認沒有留下任何本教材建立的資源。

```bash
for c in list-agent-runtimes list-memories list-gateways list-policy-engines list-online-evaluation-configs \
         list-workload-identities list-oauth2-credential-providers list-api-key-credential-providers; do
  printf '%s: ' $c; aws bedrock-agentcore-control $c --output json | jq -c '[.. | arrays | length] | max // 0'
done
aws cloudformation list-stacks --stack-status-filter CREATE_COMPLETE UPDATE_COMPLETE --query 'StackSummaries[].StackName' --output text
aws ssm get-parameters-by-path --path /app/customersupport --recursive --query 'length(Parameters)'
aws s3 ls | grep -E 'cdk-hnb659fds' || echo "S3：沒有 CDK 資產桶"
aws logs describe-log-groups --query 'logGroups[].logGroupName' --output text | tr '\t' '\n' \
  | grep -E 'bedrock-agentcore|workshop-|aws/spans|application-signals' || echo "日誌：沒有工作坊的日誌群組"
```

**預期輸出**：

```
list-agent-runtimes: 0
list-memories: 0
list-gateways: 0
list-policy-engines: 0
list-online-evaluation-configs: 0
list-workload-identities: 0
list-oauth2-credential-providers: 0
list-api-key-credential-providers: 0
                                         ← CloudFormation：沒有 agentcore-workshop-prereqs、AgentCore-*、CDKToolkit
0
S3：沒有 CDK 資產桶
日誌：沒有工作坊的日誌群組
```

> 💡 CloudFormation 那一行若出現其他堆疊，只要不是 `agentcore-workshop-prereqs`、`AgentCore-CustomerSupport-default`、`CDKToolkit`，就與本教材無關。

<details><summary>畫面參考（0.30.0）</summary>

![殘留檢查](images/c1_04_residual_check.jpg)

</details>

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| `agentcore deploy` 後資源還在 | 只執行了 `remove all` 沒有 deploy，或 deploy 失敗 | 再執行 `agentcore deploy --yes`；仍失敗就直接 `aws cloudformation delete-stack --stack-name AgentCore-CustomerSupport-default` |
| 找不到 `/tmp/workshop/CustomerSupport` | CloudShell 重新啟動後 `/tmp` 被清空 | `99-cleanup.sh` 會改為直接刪除 `AgentCore-CustomerSupport-default` 堆疊 |
| `delete-bucket` 回 `BucketNotEmpty` | 桶裡還有舊版本物件 | 先執行 Step 3 的 `object_versions.delete()` |
| 建立過 CloudWatch Omni | `agentcore remove all` 不會處理 | 依工作坊 Summary 先刪 space 再刪 domain |

---

## 實測發現與注意事項

| # | 發現 | 影響 | 建議 |
|---|---|---|---|
| 1 | 新帳號使用 Anthropic 模型需先送 use case；Sonnet 5.5 送出後仍未開通 | Lab 1 卡在 AccessDenied | 提早送表單；load.py 保留可切換的模型 ID |
| 2 | agentcore deploy 接管線（\| tail）看不到進度 | 誤以為卡住而中斷 | deploy 不要接管線 |
| 3 | 主控台若在其他分頁開了 CloudShell 面板，會奪走同一 Session | 終端機 detached | 只保留一個 CloudShell 分頁 |
| 4 | 模型轉述偶有偏差（耳機類別、音訊退貨條件） | 評估分數 0.86／0.88 | 以線上評估持續監控，關鍵規則放 Policy |
| 5 | 沒有 Policy 時 $500 退款直接核准 | 業務風險 | 金額、權限類規則一律放 Gateway Policy |
| 6 | Lab 2 的自訂 User-Id Header 可被偽造 | 記憶可能被冒用 | 正式環境以 JWT sub 當 actor（Lab 4 做法） |
| 7 | 工作坊在實測後改版（CLI 0.30.0 → 1.3.0，Lab 7 個 → 10 個） | 舊指令多數無法在新版執行 | 釘選 CLI 版本；重跑前先比對工作坊現況 |
| 8 | （1.3.0）CLI 開啟 Transaction Search 在新帳號會 `AccessDeniedException` | 前置步驟失敗 | 先加 CloudWatch Logs 資源政策（見[前置準備](00-prerequisites.md)） |
| 9 | （1.3.0）`agentcore invoke` 不帶 Token 的錯誤是 CLI 本機檢查 | 誤以為伺服器端已驗證 | 直接打 REST API 確認 401／403 |
| 10 | （1.3.0）LLM 評估器看不到注入的長期記憶 | 正確的記憶回答被評為 0 分 | 讀評語；需要時提供 ground truth |
| 11 | （1.3.0）Agent 先追問、沒呼叫工具時，Policy 不會被觸發 | 以為 Policy 沒作用（或以為有作用） | 問句帶齊參數，並從日誌確認 `Denied: … policy enforcement` |
| 12 | （1.3.0）刪除 CDKToolkit 後資產 S3 桶仍在 | 殘留儲存費用 | 執行 `99-cleanup-account.sh` |
| 13 | （1.3.0）Cognito Access Token 1 小時到期，Lab 4–7 實測超過 1 小時 | Lab 後段 401 | 以 Refresh Token 自動換新（`lib.sh` 的 `token()`） |

## 導入到企業／金融場景的建議

**身分先行**

- Runtime 與 Gateway 都用 JWT
- actor_id 取自 Token，不信任自訂 Header
- 前端用 Authorization Code＋PKCE

**治理放在邊界**

- 金額上限、角色限制寫成 Cedar
- 預設拒絕，逐一 permit
- AI 產生的政策需人工審閱

**工具重用**

- 既有 Lambda／API 透過 Gateway 變 MCP 工具
- 不改原系統程式
- Schema 描述就是工具文件

**記憶要有邊界**

- 依 actor 分區，設定過期天數
- 評估哪些個資可以被記住
- 符合資料保存規範

**可觀測＋可評估**

- Trace 自動產生，無需埋點
- 線上評估分數設警示
- 保留決策紀錄供稽核

**成本與清理**

- 索引比例依環境調整
- 實驗結束跑 99-cleanup.sh，再跑 99-cleanup-account.sh
- 日誌群組、Retain 的 S3 桶、帳號層級設定不在堆疊裡，要另外刪除

## Repo 對照：腳本與程式碼

github.com/ChunPingWang/aws-agentcore-tutorial

| 路徑 | 內容 |
|---|---|
| scripts/00-setup-cloudshell.sh | CloudShell 工具鏈：Node 22、uv、jq、AgentCore CLI 1.3.0；路徑改到 /tmp |
| scripts/lab1.sh … lab7.sh | 每個 Lab 的完整指令（MODEL=sonnet45 預設改用 Sonnet 4.5） |
| scripts/lab1-local.sh | Lab 1 本機測試：背景啟動 agentcore dev 並送出測試問句 |
| scripts/lab4-user-token.sh | 建立 Cognito 測試使用者，Access／Refresh Token 寫入 $WORK（由操作者本人執行） |
| scripts/99-cleanup.sh | remove all＋deploy、刪除前置堆疊、選用刪除 CDKToolkit、殘留檢查 |
| scripts/99-cleanup-account.sh | CDK 資產桶、工作坊日誌群組、選用還原 Transaction Search |
| labs/lab1 … lab7 | 現行工作坊程式碼：pyproject.toml、main.py、session.py、client.py、schema、frontend.py、index.html、sse.jq |
| docs/ | Step by Step 文件（CLI 1.3.0 實測） |
| docs/logs/ | 2026-11-30 各 Lab 的完整實測輸出 |
| docs/images/ | 已遮蔽帳號 ID 的截圖（CLI 0.30.0）；簡報 PPTX 為舊版內容 |

---

[← 上一步：Lab 7](07-lab7-policy.md)・[回到 README](../README.md)・[延伸閱讀：Lab 8–10 概覽 →](09-lab8-10-overview.md)

