# Lab 8–10 與 Bonus 概覽（現行工作坊新增，本 repo 未實作）

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> 📖 **延伸閱讀（不是 Step by Step）**：本頁只整理概念與工作坊的指令重點，**沒有實作、也沒有實測**。要動手請直接照工作坊頁面操作。
>
> ⚠️ **版本說明**：本頁整理自現行工作坊（AgentCore CLI `1.3.0`，2026-11-30 比對）的頁面內容。這些 Lab 是 2026-11-01 實測之後才加入的，本 repo 沒有對應的腳本、程式碼與截圖，以下指令也未實測。實作時請以工作坊頁面為準。

這幾個 Lab 都接在 Lab 7 之後，沿用同一個 `CustomerSupport` 專案、`my-gateway-secure` 與 `SupportPolicyEngine`。

| Lab | 工作坊頁面 | 主題 | 新用到的指令 |
|---|---|---|---|
| 7 Bonus | [Policy Guardrails](https://catalog.workshops.aws/agentcore-getting-started/en-US/80-lab7-policies/83-guardrails) | 擋下退款理由中的敏感資訊（僅 us-east-1） | `agentcore add policy`、`agentcore remove policy` |
| 8 | [Zero-Code Agents with AgentCore Harness](https://catalog.workshops.aws/agentcore-getting-started/en-US/85-lab8-harness) | 不寫程式，以宣告方式建立 Agent | `agentcore add harness`、`agentcore add credentials oauth`、`agentcore invoke --harness`、`agentcore harness exec` |
| 9 | [Optimizing Agent Quality](https://catalog.workshops.aws/agentcore-getting-started/en-US/86-lab9-optimization) | AI 產生的改善建議與 A/B 測試 | `agentcore eval recommendation start`、`agentcore eval config-bundle create`、`agentcore eval ab-test config-based run` |
| 10 | [Web Search with AgentCore Gateway](https://catalog.workshops.aws/agentcore-getting-started/en-US/88-lab10-websearch) | 讓網搜通過 Policy，並支援日期條件 | `agentcore add policy`（`web_search_policy`） |

## Lab 7 Bonus：Policy Guardrails

- 在既有的 Policy Engine 上再加一條政策，擋下退款理由裡的敏感資訊
- 部署後測試所有政策路徑，並以 `agentcore logs runtime --name CustomerSupport --since 15m --query "process_refund"` 對照
- 只在 us-east-1 提供

## Lab 8：AgentCore Harness

- `agentcore add harness --name OrderResearch --model '{"provider":"bedrock","modelId":"global.anthropic.claude-sonnet-5-5"}' --system-prompt "…"`：只用 CLI 設定就建立一個「訂單研究」Agent，沒有 `main.py`，定義都在 `app/OrderResearch/harness.yaml`
- 以 OAuth 對外驗證接上既有的 `my-gateway-secure`，所以 Lab 7 的 Cedar 政策同樣適用
- 以 `agentcore invoke --harness OrderResearch` 呼叫；`agentcore harness exec` 可在執行環境內下 shell 指令
- 另示範 Session 內的檔案保存、更換模型；Bonus 頁介紹 Session 儲存掛載、自訂容器映像與 Agent skills

> 工作坊註明：這個 Lab 的 OAuth 對外驗證設定是依 API 參考文件撰寫，未經實際執行驗證。

## Lab 9：Optimizing Agent Quality

- 先確認有足夠的 Trace，再以 `agentcore eval recommendation start` 產生 system prompt 與工具描述的改善建議，`agentcore eval recommendation get --id "$REC_ID" --json` 取回結果
- A/B 測試另建一個專案 `ABTestConfigBased` 與專用 Runtime，由 Gateway 分流；以 config bundle 定義 control 與 treatment，`agentcore eval ab-test get` 讀結果
- 自行建立帳號時要另建 IAM 角色 `WorkshopABTestRole-<region>`，清理時需手動刪除（見[清理與總結](08-cleanup-and-findings.md)）

## Lab 10：Web Search with AgentCore Gateway

Lab 3 加入的 WebSearch connector 沒有自己的 Cedar 政策。Lab 7 掛上 enforce 模式的 Policy Engine 後，網搜會被預設拒絕，要到這個 Lab 才放行：

```bash
agentcore add policy \
  --name web_search_policy \
  --engine SupportPolicyEngine \
  --description "Allow authenticated users to search the web" \
  --statement "permit(principal, action == AgentCore::Action::\"WebSearch___WebSearch\", resource == AgentCore::Gateway::\"${GATEWAY_ARN}\") when { (principal is AgentCore::OAuthUser) };" \
  --validation-mode ignore-all-findings
agentcore deploy
```

- 確認 connector 版本支援日期篩選
- 修改 Agent，由程式碼告訴模型今天的日期，讓「最近」這類問題能轉成日期區間
- 驗證：經 Gateway 檢查工具 Schema、帶日期區間呼叫工具、問 Agent，再以 `agentcore logs runtime --name CustomerSupport --since 15m --query '"WebSearch___WebSearch"'` 確認實際呼叫的工具
- 選做：從 Claude Code 使用這個 Gateway

---

[← 上一步：清理與總結](08-cleanup-and-findings.md)・[回到 README](../README.md)
