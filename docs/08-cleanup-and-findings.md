# 清理與總結

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁指令已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）重新執行並通過，完整輸出見 [`logs/cleanup.log`](logs/cleanup.log)。下方截圖仍是 2026-11-01 以 CLI `0.30.0` 拍攝，畫面上的指令可能不同，**請以文字中的指令與「1.3.0 實測結果」一節為準**。

- 依工作坊 Clean Up 步驟移除所有資源
- 實測發現與導入建議

對應腳本：[`scripts/99-cleanup.sh`](../scripts/99-cleanup.sh)

## ✅ 1.3.0 實測結果（2026-11-30）

```bash
DELETE_CDK_BOOTSTRAP=true ./scripts/99-cleanup.sh                     # AgentCore 資源、前置堆疊、CDKToolkit
DISABLE_TRANSACTION_SEARCH=true ./scripts/99-cleanup-account.sh       # CDK 資產桶、日誌群組、Transaction Search（本次新增）
```

| 項目 | 實測 |
|---|---|
| `agentcore remove all` + `deploy` | ✅ `AgentCore-CustomerSupport-default` 堆疊刪除，約 8 分鐘 |
| 前置堆疊 `agentcore-workshop-prereqs` | ✅ Cognito、Lambda、IAM 角色、SSM 參數一併刪除 |
| CDKToolkit 堆疊 | ✅ 刪除（這個帳號是在 Lab 1 第一次 bootstrap，確認沒有其他 CDK 專案才刪） |
| **CDK 資產桶** | ⚠️ 刪除堆疊後**仍在**（CDK 以 Retain 保留），由 `99-cleanup-account.sh` 刪除 |
| 日誌群組（Runtime、Evaluations、兩支 Lambda） | ✅ 由 `99-cleanup-account.sh` 刪除 |
| Transaction Search | ✅ 目的地還原為 X-Ray、索引比例 1%，刪除 `aws/spans`、`/aws/application-signals/data` 與資源政策 |
| 殘留檢查 | ✅ Runtime、Memory、Gateway、Policy Engine、線上評估、Workload Identity、Credential Provider 皆為 0；無 ECR、SSM、Cognito、Lambda |

> 💡 **初學者重點**
> - **AgentCore 的清理是「宣告式」的**：`agentcore remove all` 只是把 `agentcore.json` 清空，接著 `agentcore deploy` 才讓 CloudFormation 依照「空的設定」刪除雲端資源。只執行第一步，雲端資源都還在。
> - **刪了堆疊不等於刪光**：日誌群組、Retain 的 S3 桶、帳號層級設定（Transaction Search）都不屬於堆疊。每次實驗後都要另外檢查。
> - **哪些會持續計費？** Runtime、Memory、Gateway 等依用量計費，閒置時費用很低，但日誌儲存、S3 與 Transaction Search 的 Span 擷取會一直累積。

完整輸出：[`logs/cleanup.log`](logs/cleanup.log)


## Step 1–2：移除 AgentCore 資源與前置堆疊

![agentcore remove all -y → agentcore deploy：Tear down stack](images/c1_01_remove_all_deploy.jpg)

agentcore remove all --yes → agentcore deploy --yes：Tear down stack

![delete-stack agentcore-workshop-prereqs：Cognito、Lambda、IAM、SSM 一併刪除](images/c1_02_prereqs_deleted.jpg)

delete-stack agentcore-workshop-prereqs：Cognito、Lambda、IAM、SSM 一併刪除

> 現行工作坊的 Clean Up 另外列出兩項，本 repo 的腳本不處理：
> - 做過 Lab 9 的 A/B 測試：刪除 SSM 參數 `/app/customersupport/agentcore/abtest_role_arn` 與 IAM 角色 `WorkshopABTestRole-<region>`
> - 建立過 CloudWatch Omni 的 space：先刪 space 再刪 domain（`agentcore remove all` 不會處理）

## Step 3–4：CDKToolkit 與殘留檢查

![刪除 CDKToolkit 並清空資產 S3 桶（ECR 已隨堆疊刪除）](images/c1_03_cdktoolkit_deleted.jpg)

刪除 CDKToolkit 並清空資產 S3 桶（ECR 已隨堆疊刪除）

![Runtime／Memory／Gateway／堆疊／SSM／Cognito 皆為 0；剩下 4 個日誌群組](images/c1_04_residual_check.jpg)

Runtime／Memory／Gateway／堆疊／SSM／Cognito 皆為 0；剩下 4 個日誌群組

## Step 5：刪除工作坊產生的日誌群組

![Step 5：刪除工作坊產生的日誌群組](images/c1_05_log_groups_deleted.jpg)

- /aws/bedrock-agentcore/runtimes/…、evaluations/results/…
- /aws/lambda/workshop-*
- 保留 aws/spans、/aws/application-signals/data（Transaction Search 帳號層級）

> ⚠️ **注意**：Transaction Search 與 X-Ray 100% 索引是帳號設定，不再使用時可在 CloudWatch 關閉或調低比例。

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
- 實驗結束跑 99-cleanup.sh
- 日誌群組需另外刪除

## Repo 對照：腳本與程式碼

github.com/ChunPingWang/aws-agentcore-tutorial

| 路徑 | 內容 |
|---|---|
| scripts/00-setup-cloudshell.sh | CloudShell 工具鏈：Node 22、uv、jq、AgentCore CLI 1.3.0；路徑改到 /tmp |
| scripts/lab1.sh … lab7.sh | 每個 Lab 的完整指令（MODEL=sonnet45 預設改用 Sonnet 4.5） |
| scripts/lab4-user-token.sh | 建立 Cognito 測試使用者並把 Token 寫入 $WORK/.token（由操作者本人執行） |
| scripts/99-cleanup.sh | remove all＋deploy、刪除前置堆疊、選用刪除 CDKToolkit、殘留檢查 |
| labs/lab1 … lab7 | 現行工作坊程式碼：pyproject.toml、main.py、session.py、client.py、schema、frontend.py、index.html、sse.jq |
| docs/、docs/images/ | Step by Step 文件與已遮蔽帳號 ID 的截圖（CLI 0.30.0 實測）；簡報 PPTX（舊版內容） |

## 謝謝


---

[← 回到 README](../README.md)
