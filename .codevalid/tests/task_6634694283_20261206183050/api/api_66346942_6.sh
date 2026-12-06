#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUST_A_TOKEN=""
CUST_A_ID=""
CUST_B_TOKEN=""
CUST_B_ID=""
PRODUCT1_ID=""
PRODUCT2_ID=""
PRODUCT1_NAME="History Mug ${CASE_SUFFIX}"
PRODUCT2_NAME="History Notebook ${CASE_SUFFIX}"
PURCHASE_A1_ID=""
PURCHASE_A2_ID=""
PURCHASE_B1_ID=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

create_stocked_product() {
  local name="$1" desc="$2" stock="$3" body pid
  body="$(jq -n --arg name "$name" --arg description "$desc" '{name: $name, description: $description}')"
  cv_http POST /products "$body" -H "Authorization: Bearer $ADMIN_TOKEN"
  [ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  pid="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
  [ -n "$pid" ] || cv_fail "product creation returned no id" $LINENO

  body="$(jq -n --argjson quantity "$stock" '{quantity: $quantity}')"
  cv_http POST "/inventory/${pid}/restock" "$body" -H "Authorization: Bearer $ADMIN_TOKEN"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  CREATED_PRODUCT_ID="$pid"
}

# Given
cv_step Given "create products and record purchases for the customer and another customer" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create and stock two products" $LINENO
create_stocked_product "$PRODUCT1_NAME" "First history product ${CASE_SUFFIX}" 10
PRODUCT1_ID="$CREATED_PRODUCT_ID"
create_stocked_product "$PRODUCT2_NAME" "Second history product ${CASE_SUFFIX}" 10
PRODUCT2_ID="$CREATED_PRODUCT_ID"

cv_prereq "register customer A" $LINENO
REG_A="$(jq -n --arg name "History Buyer A ${CASE_SUFFIX}" --arg email "hista-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_A"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer A registration failed: HTTP $CV_HTTP_STATUS" $LINENO
CUST_A_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_A_TOKEN" ] && [ -n "$CUST_A_ID" ] || cv_fail "customer A missing token or id" $LINENO

cv_prereq "register customer B" $LINENO
REG_B="$(jq -n --arg name "History Buyer B ${CASE_SUFFIX}" --arg email "histb-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_B"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer B registration failed: HTTP $CV_HTTP_STATUS" $LINENO
CUST_B_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_B_TOKEN" ] && [ -n "$CUST_B_ID" ] || cv_fail "customer B missing token or id" $LINENO

cv_prereq "customer A makes two purchases" $LINENO
cv_http POST /purchases "$(jq -n --arg pid "$PRODUCT1_ID" '{productId: $pid, quantity: 2}')" -H "Authorization: Bearer $CUST_A_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer A purchase 1 failed: HTTP $CV_HTTP_STATUS" $LINENO
PURCHASE_A1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"

cv_http POST /purchases "$(jq -n --arg pid "$PRODUCT2_ID" '{productId: $pid, quantity: 3}')" -H "Authorization: Bearer $CUST_A_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer A purchase 2 failed: HTTP $CV_HTTP_STATUS" $LINENO
PURCHASE_A2_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"

cv_prereq "customer B makes one purchase" $LINENO
cv_http POST /purchases "$(jq -n --arg pid "$PRODUCT1_ID" '{productId: $pid, quantity: 1}')" -H "Authorization: Bearer $CUST_B_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer B purchase failed: HTTP $CV_HTTP_STATUS" $LINENO
PURCHASE_B1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"

# When
cv_step When "customer A requests their own purchase history" $LINENO
cv_http GET /purchases/me -H "Authorization: Bearer $CUST_A_TOKEN"
HIST_STATUS="$CV_HTTP_STATUS"
HIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify response lists all of customer A's purchases with product, quantity, and creation time, and nothing else" $LINENO
[ "$HIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases/me got $HIST_STATUS: $HIST_BODY" $LINENO

count="$(printf '%s' "$HIST_BODY" | jq 'length')"
[ "$count" = "2" ] || cv_fail "expected exactly 2 purchases in customer A history got $count: $HIST_BODY" $LINENO

match_a1="$(printf '%s' "$HIST_BODY" | jq --arg id "$PURCHASE_A1_ID" --arg uid "$CUST_A_ID" --arg pid "$PRODUCT1_ID" --arg pname "$PRODUCT1_NAME" '[.[] | select(.id == $id and .userId == $uid and .productId == $pid and .quantity == 2 and (.createdAt | type == "string" and length > 0) and .product.name == $pname)] | length')"
[ "$match_a1" = "1" ] || cv_fail "expected purchase A1 ($PURCHASE_A1_ID) with product, quantity 2, and createdAt in history: $HIST_BODY" $LINENO

match_a2="$(printf '%s' "$HIST_BODY" | jq --arg id "$PURCHASE_A2_ID" --arg uid "$CUST_A_ID" --arg pid "$PRODUCT2_ID" --arg pname "$PRODUCT2_NAME" '[.[] | select(.id == $id and .userId == $uid and .productId == $pid and .quantity == 3 and (.createdAt | type == "string" and length > 0) and .product.name == $pname)] | length')"
[ "$match_a2" = "1" ] || cv_fail "expected purchase A2 ($PURCHASE_A2_ID) with product, quantity 3, and createdAt in history: $HIST_BODY" $LINENO

leaked_b="$(printf '%s' "$HIST_BODY" | jq --arg bid "$PURCHASE_B1_ID" --arg uid "$CUST_A_ID" '[.[] | select(.id == $bid or .userId != $uid)] | length')"
[ "$leaked_b" = "0" ] || cv_fail "expected no purchases belonging to other customers in history got $leaked_b: $HIST_BODY" $LINENO

# Cleanup
cv_step Cleanup "remove created products and cascaded purchase records" $LINENO
if [ -n "$PRODUCT1_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT1_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi
if [ -n "$PRODUCT2_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT2_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_6"
