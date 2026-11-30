#!/usr/bin/env bash
# Lab 7：以 Cedar Policy 治理 Agent 行為（退款上限、退款理由）
# 工作坊以 Lab 6 的聊天頁測試；本腳本改用 agentcore invoke 送出相同問句。
source "$(dirname "$0")/lib.sh"
cd "$PROJECT"
ENGINE=SupportPolicyEngine

step "Step 1：新增退款 Lambda 工具"
REFUND_LAMBDA_ARN=$(ssm refund_lambda_arn)
cp "$LABS/lab7/refund_schema.json" app/CustomerSupport/tool/refund_schema.json
agentcore add gateway-target --gateway my-gateway-secure \
  --target-configuration "file://$(lambda_target ProcessRefund "$REFUND_LAMBDA_ARN" app/CustomerSupport/tool/refund_schema.json)"
agentcore deploy --yes
TOKEN=$(token)
echo "--- 尚無 Policy：\$500 退款會直接核准 ---"
invoke "I'd like a refund of \$500 for order ORD-12345 because the item was defective" \
  --session-id "$(uuid)" --bearer-token "$TOKEN"

step "Step 2：Policy Engine（enforce）"
agentcore add policy-engine --name "$ENGINE" \
  --description "Governs customer support agent tool access — refund limits and tool permissions" \
  --attach-to-gateways my-gateway-secure --attach-mode enforce

step "Step 3：Cedar 政策"
GATEWAY_ID=$(aws bedrock-agentcore-control list-gateways \
  --query "items[?contains(name, 'my-gateway-secure')].gatewayId | [0]" --output text)
GATEWAY_ARN=$(aws bedrock-agentcore-control get-gateway --gateway-identifier "$GATEWAY_ID" --query gatewayArn --output text)
echo "Gateway ARN: $GATEWAY_ARN" | sed -E 's/[0-9]{12}/************/'
agentcore add policy --name refund_limit_policy --engine "$ENGINE" \
  --description "Allow refunds under 100 dollars only" \
  --statement "permit(principal, action == AgentCore::Action::\"ProcessRefund___process_refund\", resource == AgentCore::Gateway::\"${GATEWAY_ARN}\") when { context.input.amount < 100 };"
# 預設拒絕：enforce 模式下每個工具都要有明確的 permit，否則保固查詢也會被擋
agentcore add policy --name warranty_check_policy --engine "$ENGINE" \
  --description "Allow all authenticated users to check warranties" \
  --statement "permit(principal, action == AgentCore::Action::\"WarrantyCheck___check_warranty\", resource == AgentCore::Gateway::\"${GATEWAY_ARN}\") when { (principal is AgentCore::OAuthUser) };" \
  --validation-mode ignore-all-findings
agentcore deploy --yes

step "Step 4：驗證政策"
TOKEN=$(token)
for q in "I need a refund of \$50 for order ORD-12345. The item arrived damaged." \
         "Process a refund of \$500 for order ORD-67890. I want a full refund." \
         "Check the warranty for PROD-002"; do
  echo "### $q"
  invoke "$q" --session-id "$(uuid)" --bearer-token "$TOKEN"
done
# 上面的 $500 問句沒有理由，Agent 通常會先追問理由、還沒呼叫工具，所以看不到 Policy 的效果。
# 帶上理由再送一次，Agent 才會真的呼叫 ProcessRefund，這時才由 Gateway 的 Policy 擋下
echo "### 帶理由再試 \$500（應被 refund_limit_policy 擋下）"
invoke "Process a refund of \$500 for order ORD-67890 because the item was defective." \
  --session-id "$(uuid)" --bearer-token "$TOKEN"

step "Step 5（Bonus）：依退款理由禁止"
agentcore add policy --name refund_reason_policy --engine "$ENGINE" \
  --description "Forbid refunds when the reason does not mention defective" \
  --statement "forbid(principal, action == AgentCore::Action::\"ProcessRefund___process_refund\", resource == AgentCore::Gateway::\"${GATEWAY_ARN}\") unless { context.input.reason like \"*defective*\" || context.input.reason like \"*Defective*\" };" \
  --validation-mode ignore-all-findings
agentcore deploy --yes
for q in "I need a refund of \$50 for order ORD-99999 because the item was defective" \
         "I need a refund of \$50 for order ORD-11111 because I changed my mind"; do
  echo "### $q"
  invoke "$q" --session-id "$(uuid)" --bearer-token "$TOKEN"
done

step "確認是 Policy 擋下的（Gateway 回傳給 Agent 的拒絕訊息）"
# $500：permit 只允許 amount < 100，沒有任何 permit 符合 → 預設拒絕（denied by default）
# changed my mind：refund_reason_policy 的 forbid 命中
sleep 30
agentcore logs runtime --name CustomerSupport --since 15m \
  | grep -oE 'Denied: Tool call not allowed due to policy enforcement \[[^]]*\]' | sort | uniq -c \
  || echo "日誌中尚未看到拒絕紀錄（日誌可能延遲 1–2 分鐘）"
