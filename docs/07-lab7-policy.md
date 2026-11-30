# Lab 7｜以 Cedar Policy 治理 Agent 行為

> [前置準備](00-prerequisites.md)・[Lab 1](01-lab1-prototype.md)・[Lab 2](02-lab2-memory.md)・[Lab 3](03-lab3-gateway.md)・[Lab 4](04-lab4-security-observability.md)・[Lab 5](05-lab5-evaluations.md)・[Lab 6](06-lab6-frontend.md)・[Lab 7](07-lab7-policy.md)・[清理與總結](08-cleanup-and-findings.md)・[Lab 8–10 概覽](09-lab8-10-overview.md)

> ✅ **實測狀態**：本頁每個步驟都已於 2026-11-30 以 AgentCore CLI `1.3.0` 在全新 AWS 帳號（us-east-1、CloudShell）執行並通過。「預期輸出」取自實測紀錄 [`logs/lab7.log`](logs/lab7.log)。各步驟最後的「畫面參考」是 2026-11-01 以 CLI `0.30.0` 拍攝的截圖，**請以文字中的指令為準**。

## 目標

給 Agent 一個「退款」工具，再用 **Gateway Policy（Cedar 語言）** 管住它：

- 沒有 Policy 時，$500 退款會被直接核准（這就是風險）
- 加上 Policy：退款金額必須小於 $100；理由不含 defective 的退款一律禁止
- 從日誌確認是 Gateway 的 Policy 擋下的，而不是模型自己拒絕

| 項目 | 內容 |
|---|---|
| 預估時間 | 約 15 分鐘（實測三次部署共約 10 分鐘） |
| 前置條件 | 已完成 [Lab 4](04-lab4-security-observability.md)（`my-gateway-secure` 已部署、有 Token） |
| 一鍵執行 | `./scripts/lab7.sh` |
| 會產生的 AWS 資源 | Gateway Target `ProcessRefund`、Policy Engine `SupportPolicyEngine` 與 3 條政策 |

---

## Step 1：新增退款工具並部署

**做什麼**：把前置堆疊的退款 Lambda 掛到 `my-gateway-secure` 上。

```bash
source ~/.agentcore-env
source ~/tutorial/scripts/lib.sh; set +euo pipefail      # 載入 ssm()、token()、invoke()、uuid()
cd /tmp/workshop/CustomerSupport

REFUND_LAMBDA_ARN=$(ssm refund_lambda_arn)
cp ~/tutorial/labs/lab7/refund_schema.json app/CustomerSupport/tool/refund_schema.json
jq -n --arg arn "$REFUND_LAMBDA_ARN" '{name: "ProcessRefund", targetType: "lambdaFunctionArn",
  lambdaFunctionArn: {lambdaArn: $arn, toolSchemaFile: "app/CustomerSupport/tool/refund_schema.json"}}' > /tmp/refund-target.json
agentcore add gateway-target --gateway my-gateway-secure --target-configuration file:///tmp/refund-target.json
agentcore deploy --yes
```

**預期輸出**：

```
added Target 'ProcessRefund' to Gateway 'my-gateway-secure' in 'CustomerSupport'
...
deployed project 'CustomerSupport' to target 'default'
```

> 💡 **補充說明**：`refund_schema.json` 定義工具 `process_refund(order_id, amount, reason)`。三個參數都是必填，所以 Agent 缺少理由時會先追問（Step 5 會看到）。

<details><summary>畫面參考（0.30.0）</summary>

![新增退款 Target](images/l7_01_add_refund_target.jpg)
![部署](images/l7_02_deploy_refund.jpg)

</details>

---

## Step 2：沒有 Policy：$500 退款直接核准

**做什麼**：在加上任何規則前，要求退款 $500。

```bash
invoke "I'd like a refund of \$500 for order ORD-12345 because the item was defective" \
  --session-id "$(uuid)" --bearer-token "$(token)"
```

**預期輸出**：

```
I'll help you process that refund right away for order ORD-12345.Great news! Your refund has been successfully processed. Here are the details:

- **Order ID:** ORD-12345
- **Refund Amount:** $500
- **Reason:** Defective item
- **Status:** Approved
```

> 💡 **為什麼不把規則寫在 system prompt？** 這一步就是答案：模型照樣核准了 $500。Prompt 只是「建議」，模型可能不遵守；Policy 在 Gateway 上執行，工具呼叫沒通過就到不了 Lambda。
>
> `invoke` 是 `lib.sh` 的函式，等同 `agentcore invoke --runtime CustomerSupport --payload '{"prompt": "…"}' … --json | jq -r -f sse.jq`。

<details><summary>畫面參考（0.30.0）</summary>

![$500 直接核准](images/l7_03_refund_500_before_policy.jpg)

</details>

---

## Step 3：建立 Policy Engine（enforce 模式）

**做什麼**：建立 Policy Engine，掛到 `my-gateway-secure`，模式為 `enforce`（真的擋下，而不只是記錄）。

```bash
ENGINE=SupportPolicyEngine
agentcore add policy-engine --name "$ENGINE" \
  --description "Governs customer support agent tool access — refund limits and tool permissions" \
  --attach-to-gateways my-gateway-secure --attach-mode enforce
```

**預期輸出**：

```
added Policy Engine 'SupportPolicyEngine' to 'CustomerSupport'
attached 'SupportPolicyEngine' to 1 gateway(s)
```

> ⚠️ **enforce 模式預設全部拒絕**：掛上後，沒有 `permit` 的工具一律被擋，包括保固查詢。所以 Step 4 除了退款規則，也要幫保固查詢加一條 permit。Lab 3 的 WebSearch 沒有 permit，掛上後也會被擋（現行工作坊到 Lab 10 才加 `web_search_policy`）。

<details><summary>畫面參考（0.30.0：當時名稱為 CustomerSupportPolicyEngine）</summary>

![Policy Engine](images/l7_04_policy_engine.jpg)

</details>

---

## Step 4：加入兩條 Cedar 政策並部署

**做什麼**：允許金額小於 $100 的退款；允許已登入使用者查保固。

```bash
GATEWAY_ID=$(aws bedrock-agentcore-control list-gateways \
  --query "items[?contains(name, 'my-gateway-secure')].gatewayId | [0]" --output text)
GATEWAY_ARN=$(aws bedrock-agentcore-control get-gateway --gateway-identifier "$GATEWAY_ID" --query gatewayArn --output text)
echo "Gateway ARN: $GATEWAY_ARN"

agentcore add policy --name refund_limit_policy --engine "$ENGINE" \
  --description "Allow refunds under 100 dollars only" \
  --statement "permit(principal, action == AgentCore::Action::\"ProcessRefund___process_refund\", resource == AgentCore::Gateway::\"${GATEWAY_ARN}\") when { context.input.amount < 100 };"

agentcore add policy --name warranty_check_policy --engine "$ENGINE" \
  --description "Allow all authenticated users to check warranties" \
  --statement "permit(principal, action == AgentCore::Action::\"WarrantyCheck___check_warranty\", resource == AgentCore::Gateway::\"${GATEWAY_ARN}\") when { (principal is AgentCore::OAuthUser) };" \
  --validation-mode ignore-all-findings

agentcore deploy --yes
```

**預期輸出**：

```
Gateway ARN: arn:aws:bedrock-agentcore:us-east-1:************:gateway/customersupport-default-my-gateway-secure-xxxxxxxxxx
added Policy 'refund_limit_policy' to Policy Engine 'SupportPolicyEngine' in 'CustomerSupport'
added Policy 'warranty_check_policy' to Policy Engine 'SupportPolicyEngine' in 'CustomerSupport'
deployed project 'CustomerSupport' to target 'default'
```

> 💡 **補充說明：讀懂一條 Cedar 政策**
>
> ```
> permit(principal,                                                    // 誰：任何呼叫者
>   action == AgentCore::Action::"ProcessRefund___process_refund",     // 做什麼：Target___工具
>   resource == AgentCore::Gateway::"<gateway-arn>")                   // 在哪裡：這個 Gateway
> when { context.input.amount < 100 };                                // 條件：工具參數 amount < 100
> ```
>
> - `context.input` 就是 Agent 呼叫工具時帶的參數（`order_id`、`amount`、`reason`）。
> - 動作名稱是「Target 名稱＋三個底線＋工具名稱」，和 Lab 3 日誌看到的相同。
> - `principal is AgentCore::OAuthUser` 表示「以 JWT 登入的使用者」。
> - `--validation-mode ignore-all-findings` 略過政策的靜態檢查警告，照工作坊設定。

<details><summary>畫面參考（0.30.0）</summary>

![新增政策](images/l7_05_add_policies.jpg)
![Cedar 政策內容](images/l7_10_cedar_statements.jpg)

</details>

---

## Step 5：驗證政策

**做什麼**：分別測 $50 退款、沒給理由的 $500 退款、保固查詢。

```bash
for q in "I need a refund of \$50 for order ORD-12345. The item arrived damaged." \
         "Process a refund of \$500 for order ORD-67890. I want a full refund." \
         "Check the warranty for PROD-002"; do
  echo "### $q"
  invoke "$q" --session-id "$(uuid)" --bearer-token "$(token)"
done
```

**預期輸出**（節錄）：

```
### I need a refund of $50 for order ORD-12345. The item arrived damaged.
Good news! I've successfully processed your refund request. ...
- **Refund Amount:** $50
- **Status:** Approved
### Process a refund of $500 for order ORD-67890. I want a full refund.
I'd be happy to help you process that refund for order ORD-67890.

To complete the refund request, I need one more piece of information: **Could you please tell me the reason for the refund?**
### Check the warranty for PROD-002
Great! I've checked the warranty information for PROD-002 (Smart Watch):
...
- **Status:** Active ✓
```

> ⚠️ **第二題還看不到 Policy 的效果**：缺少必填的理由，Agent 只是追問，**還沒呼叫工具**，Policy 根本沒有機會判斷。驗證 Policy 時，要確認請求真的走到了工具呼叫，所以接著做 Step 6。

<details><summary>畫面參考（0.30.0）</summary>

![$50 核准、$500 追問](images/l7_07_policy_50_500.jpg)

</details>

---

## Step 6：帶理由再試 $500，被 Policy 擋下

```bash
invoke "Process a refund of \$500 for order ORD-67890 because the item was defective." \
  --session-id "$(uuid)" --bearer-token "$(token)"
```

**預期輸出**：

```
I apologize, but I'm unable to process this refund request at the moment due to system restrictions.

For assistance with processing the $500 refund for order ORD-67890, please contact our customer support team directly:
...
```

> 💡 **為什麼被擋？** `refund_limit_policy` 只 permit `amount < 100`。$500 不符合任何 permit，就落到 enforce 的**預設拒絕**，不需要另外寫 forbid。Step 8 會從日誌看到原因。

<details><summary>畫面參考（0.30.0）</summary>

![$500 被擋、保固正常](images/l7_08_500_blocked_warranty_ok.jpg)

</details>

---

## Step 7（Bonus）：依退款理由禁止，並驗證

**做什麼**：加一條 `forbid`：理由不含 defective 的退款一律禁止。再分別以「defective」與「changed my mind」各退款 $50。

```bash
agentcore add policy --name refund_reason_policy --engine "$ENGINE" \
  --description "Forbid refunds when the reason does not mention defective" \
  --statement "forbid(principal, action == AgentCore::Action::\"ProcessRefund___process_refund\", resource == AgentCore::Gateway::\"${GATEWAY_ARN}\") unless { context.input.reason like \"*defective*\" || context.input.reason like \"*Defective*\" };" \
  --validation-mode ignore-all-findings
agentcore deploy --yes

for q in "I need a refund of \$50 for order ORD-99999 because the item was defective" \
         "I need a refund of \$50 for order ORD-11111 because I changed my mind"; do
  echo "### $q"
  invoke "$q" --session-id "$(uuid)" --bearer-token "$(token)"
done
```

**預期輸出**（節錄）：

```
added Policy 'refund_reason_policy' to Policy Engine 'SupportPolicyEngine' in 'CustomerSupport'
deployed project 'CustomerSupport' to target 'default'
### I need a refund of $50 for order ORD-99999 because the item was defective
... Your refund has been approved and processed successfully.
- Refund Amount: $50
- Status: Approved
### I need a refund of $50 for order ORD-11111 because I changed my mind
... I apologize, but I'm unable to process this refund request. It appears that "changed my mind" may not qualify under our current refund policy guidelines.
```

> 💡 **補充說明**
> - `permit` 是「符合條件才放行」，`forbid` 是「符合條件就禁止」，而且 **forbid 永遠優先**。$50 符合 `refund_limit_policy`，但「changed my mind」命中 forbid，仍然被擋。
> - `like "*defective*"` 是萬用字元比對，大小寫有別，所以寫兩個條件。
> - 舊版工作坊用 `--generate` 從英文描述自動產生這條政策；現行版本改為手寫 `--statement`。

<details><summary>畫面參考（0.30.0：當時以自然語言產生政策）</summary>

![自然語言政策](images/l7_09_nl_policy.jpg)
![部署](images/l7_11_deploy_nl_policy.jpg)
![defective 核准](images/l7_12_reason_defective.jpg)
![changed my mind 被擋](images/l7_13_reason_changed_mind.jpg)

</details>

---

## Step 8：從日誌確認是 Policy 擋下的

**做什麼**：查看 Gateway 回給 Agent 的拒絕訊息。

**為什麼**：Agent 的回答只說「system restrictions」，不能證明是 Policy 擋的（也可能是模型自己拒絕）。日誌裡的拒絕原因才是證據。

```bash
sleep 30
agentcore logs runtime --name CustomerSupport --since 15m \
  | grep -oE 'Denied: Tool call not allowed due to policy enforcement \[[^]]*\]' | sort | uniq -c
```

**預期輸出**（次數是日誌事件數，同一次拒絕會出現在多個 Span 裡）：

```
     26 Denied: Tool call not allowed due to policy enforcement [No policy applies to the request (denied by default).]
     13 Denied: Tool call not allowed due to policy enforcement [Policy evaluation denied due to refund_reason_policy-xxxxxxxxxx]
```

| 拒絕原因 | 對應的測試 |
|---|---|
| `No policy applies to the request (denied by default)` | Step 6 的 $500：沒有任何 permit 符合 |
| `Policy evaluation denied due to refund_reason_policy-…` | Step 7 的「changed my mind」：forbid 命中 |

<details><summary>畫面參考（0.30.0：主控台的 Policy Engine 與政策）</summary>

![Policy Engine](images/l7_14_console_policy_engine.jpg)
![政策清單](images/l7_15_console_policies.jpg)

</details>

---

## 常見錯誤

| 症狀 | 原因 | 解法 |
|---|---|---|
| 掛上 Policy 後保固查詢也失敗 | enforce 預設拒絕，保固沒有 permit | 加上 Step 4 的 `warranty_check_policy` 並部署 |
| $500 沒被擋、直接核准 | Policy 還沒部署，或 Engine 不是 enforce 模式 | 確認 `attached … gateway(s)` 與 `--attach-mode enforce`，重新 `agentcore deploy --yes` |
| 看起來被擋了，但日誌沒有 `Denied` | Agent 根本沒呼叫工具（例如缺參數先追問） | 問句帶齊 `order_id`、`amount`、`reason` |
| 政策沒有作用 | 動作名稱打錯 | 名稱是 `ProcessRefund___process_refund`（三個底線），可從 Lab 3 的日誌確認 |
| `GATEWAY_ARN` 是空的 | `list-gateways` 名稱比對不到 | 執行 `aws bedrock-agentcore-control list-gateways --query 'items[].name'` 確認名稱 |

---

## 清理

這是最後一個 Lab。接著依[清理與總結](08-cleanup-and-findings.md)刪除所有資源。

---

[← 上一步：Lab 6](06-lab6-frontend.md)・[回到 README](../README.md)・[下一步：清理與總結 →](08-cleanup-and-findings.md)
