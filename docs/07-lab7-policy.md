# Lab 7｜以 Cedar Policy 治理 Agent

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁指令已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）重新執行並通過，完整輸出見 [`logs/lab7.log`](logs/lab7.log)。下方截圖仍是 2026-11-01 以 CLI `0.30.0` 拍攝，畫面上的指令可能不同，**請以文字中的指令與「1.3.0 實測結果」一節為準**。

- 規則放在 Gateway 邊界，不寫在 Agent 程式裡
- 確定性執行、可稽核、不需重新部署 Agent

對應腳本：[`scripts/lab7.sh`](../scripts/lab7.sh)

## ✅ 1.3.0 實測結果（2026-11-30）

| 情境 | 預期 | 實測 |
|---|---|---|
| 尚無 Policy，$500 退款 | 直接核准（這就是風險） | ✅ `Status: Approved` |
| Policy Engine（enforce）＋ `refund_limit_policy`、`warranty_check_policy` | 部署成功 | ✅ |
| $50 退款（商品損壞） | 核准 | ✅ Approved |
| $500 退款、沒給理由 | — | Agent 先追問理由，**還沒呼叫工具** |
| $500 退款、理由是 defective | 被擋 | ✅ 兩次都回「unable to process … due to system restrictions」 |
| 保固查詢 PROD-002 | 仍可使用 | ✅（有 `warranty_check_policy` 的 permit） |
| Bonus：$50、理由 defective | 核准 | ✅ |
| Bonus：$50、理由 changed my mind | 被 `refund_reason_policy` 擋 | ✅ |

日誌中 Gateway 回給 Agent 的拒絕原因：

```
Denied: Tool call not allowed due to policy enforcement [No policy applies to the request (denied by default).]
Denied: Tool call not allowed due to policy enforcement [Policy evaluation denied due to refund_reason_policy-…]
```

> 💡 **初學者重點**
> - **為什麼不把規則寫在 system prompt？** 第一個測試就是答案：沒有 Policy 時，模型照樣核准 $500。Prompt 是「建議」，模型可能不遵守；Policy 在 Gateway 上執行，工具呼叫沒通過就到不了 Lambda。
> - **Cedar 的兩個關鍵字**：`permit` 是「符合條件才放行」，`forbid` 是「符合條件就禁止」，而且 forbid 永遠優先。enforce 模式下預設全部拒絕，所以保固查詢也要有自己的 permit，否則會一起被擋。
> - **$500 為什麼是「denied by default」？** `refund_limit_policy` 只 permit `amount < 100`。$500 不符合任何 permit，就落到預設拒絕，不需要另外寫 forbid。
> - **動作名稱**：`ProcessRefund___process_refund` 是「Target 名稱＋三個底線＋工具名稱」，和 Lab 3 日誌看到的格式相同。
> - **測試要觸發工具**：沒給理由的 $500 問句，Agent 只是追問、沒呼叫工具，Policy 根本沒有機會判斷。驗證 Policy 時，要確認請求真的走到了工具呼叫。

> ⚠️ **實測調整**：原本 `lab7.sh` 只送出沒有理由的 $500 問句，看不到 Policy 的效果。現在加上「帶理由再試 $500」，並在最後從日誌列出 Gateway 的拒絕原因。

完整輸出：[`logs/lab7.log`](logs/lab7.log)


## Step 1：新增退款工具

![add gateway-target ProcessRefund（Lambda workshop-process-refund）](images/l7_01_add_refund_target.jpg)

add gateway-target ProcessRefund（Lambda workshop-process-refund）

![部署完成，Gateway 多了 ProcessRefund Target](images/l7_02_deploy_refund.jpg)

部署完成，Gateway 多了 ProcessRefund Target

## Step 2：沒有 Policy：$500 退款直接核准

![Step 2：沒有 Policy：$500 退款直接核准](images/l7_03_refund_500_before_policy.jpg)

- 「訂單 ORD-12345 商品瑕疵，退款 $500」
- Agent 立即呼叫 process_refund，狀態 Approved
- 只要使用者開口，Agent 就會照做

> ⚠️ **注意**：這正是需要治理的原因：靠 Prompt 叫模型「不要退太多」不是可靠的控制。

## Step 3：建立 Policy Engine（ENFORCE）與 Cedar 政策

![add policy-engine CustomerSupportPolicyEngine --attach-to-gateways my-gateway-secure --attach-mode ENFORCE](images/l7_04_policy_engine.jpg)

截圖為舊版；現行工作坊的引擎名稱是 `SupportPolicyEngine`，參數值改為小寫：

```bash
agentcore add policy-engine \
  --name SupportPolicyEngine \
  --description "Governs customer support agent tool access — refund limits and tool permissions" \
  --attach-to-gateways my-gateway-secure \
  --attach-mode enforce
```

- 新增 Lambda target 一樣改用 `--target-configuration file://…`（見 scripts/lab7.sh）
- `--validation-mode` 的值為 `ignore-all-findings`

![add policy refund_limit_policy、warranty_check_policy 後部署](images/l7_05_add_policies.jpg)

add policy refund_limit_policy、warranty_check_policy 後部署

## 三條 Cedar 政策

```
// refund_limit_policy
permit(principal,
  action == AgentCore::Action::"ProcessRefund___process_refund",
  resource == AgentCore::Gateway::"<gateway-arn>")
when { context.input.amount < 100 };

// warranty_check_policy
permit(principal,
  action == AgentCore::Action::"WarrantyCheck___check_warranty",
  resource == AgentCore::Gateway::"<gateway-arn>")
when { (principal is AgentCore::OAuthUser) };

// refund_reason_policy（現行工作坊：手寫 --statement）
forbid(principal,
  action == AgentCore::Action::"ProcessRefund___process_refund",
  resource == AgentCore::Gateway::"<gateway-arn>")
unless { context.input.reason like "*defective*" ||
         context.input.reason like "*Defective*" };
```

**預設拒絕＋明確允許**

- 掛上 ENFORCE 後，沒有 permit 的工具一律被擋
- context.input 是工具呼叫的參數
- forbid 優先於 permit
- 第三條在舊版由 `--generate` 從英文描述產生；現行工作坊已改為手寫 `--statement`
- Lab 3 加入的 WebSearch 沒有 permit，掛上 enforce 後會被擋；現行工作坊到 Lab 10 才加 `web_search_policy` 放行

## Step 4：檢查 agentcore.json 中的政策

![Step 4：檢查 agentcore.json 中的政策](images/l7_10_cedar_statements.jpg)

- 三條政策都寫在 policyEngines 底下
- Gateway ARN 已遮蔽
- 截圖中 refund_reason_policy 的條件是舊版由模型產生的；現行版本為手寫
- 無論來源，政策都請人工審閱再上線

## Step 5：測試：$50 核准；$500 先被追問理由

![Step 5：測試：$50 核准；$500 先被追問理由](images/l7_07_policy_50_500.jpg)

- $50（到貨損壞）→ 核准
- $500 沒有給理由 → Agent 先詢問退款原因
- 此時還沒呼叫工具，Policy 尚未介入

## Step 6：帶理由再試 $500：被 Policy 擋下

![Step 6：帶理由再試 $500：被 Policy 擋下](images/l7_08_500_blocked_warranty_ok.jpg)

- Agent 嘗試呼叫 process_refund → Gateway 拒絕
- Agent 改請客戶聯絡客服人工處理
- 保固查詢仍正常（warranty_check_policy 允許 OAuthUser）

> 💡 **重點**：決策發生在 Gateway，與模型怎麼想無關；每次決策都會記錄供稽核。

## Step 7（Bonus）：依退款理由禁止（舊版以自然語言產生）

![add policy refund_reason_policy --generate "Forbid refunds when the reason does not contain the word defective"](images/l7_09_nl_policy.jpg)

截圖為舊版的 `--generate`。現行工作坊的指令：

```bash
agentcore add policy \
  --name refund_reason_policy \
  --engine SupportPolicyEngine \
  --description "Forbid refunds when the reason does not mention defective" \
  --statement "forbid(principal, action == AgentCore::Action::\"ProcessRefund___process_refund\", resource == AgentCore::Gateway::\"${GATEWAY_ARN}\") unless { context.input.reason like \"*defective*\" || context.input.reason like \"*Defective*\" };" \
  --validation-mode ignore-all-findings
```

![部署後輸出 refund_reason_policy 的 ID／ARN](images/l7_11_deploy_nl_policy.jpg)

部署後輸出 refund_reason_policy 的 ID／ARN

## Step 8：驗證理由條件

![$50＋理由 defective → 核准](images/l7_12_reason_defective.jpg)

$50＋理由 defective → 核准

![$50＋理由「改變心意」→ 被擋，Agent 改問商品與收貨時間](images/l7_13_reason_changed_mind.jpg)

$50＋理由「改變心意」→ 被擋，Agent 改問商品與收貨時間

## 主控台：Policy Engine 與政策

![政策引擎 CustomerSupportPolicyEngine：作用中](images/l7_14_console_policy_engine.jpg)

政策引擎（截圖為舊名 CustomerSupportPolicyEngine，現行為 SupportPolicyEngine）：作用中

![關聯閘道為「已強制執行」；三條政策皆「作用中（已驗證）」](images/l7_15_console_policies.jpg)

關聯閘道為「已強制執行」；三條政策皆「作用中（已驗證）」


---

[← 回到 README](../README.md)
