#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUSTOMER_TOKEN=""
CUSTOMER_ID=""
PRODUCT1_ID=""
PRODUCT2_ID=""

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
cv_step Given "create two stocked products and register a customer" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create first product with 5 units" $LINENO
create_stocked_product "Single Item A ${CASE_SUFFIX}" "First product for api_66346942_5 ${CASE_SUFFIX}" 5
PRODUCT1_ID="$CREATED_PRODUCT_ID"

cv_prereq "create second product with 5 units" $LINENO
create_stocked_product "Single Item B ${CASE_SUFFIX}" "Second product for api_66346942_5 ${CASE_SUFFIX}" 5
PRODUCT2_ID="$CREATED_PRODUCT_ID"

cv_prereq "register customer account" $LINENO
REG_BODY="$(jq -n --arg name "Cart Tester ${CASE_SUFFIX}" --arg email "cart-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUSTOMER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUSTOMER_TOKEN" ] && [ -n "$CUSTOMER_ID" ] || cv_fail "customer registration missing token or id" $LINENO

# When
cv_step When "customer submits multi-product purchase payloads" $LINENO
CART_ONLY_BODY="$(jq -n --arg p1 "$PRODUCT1_ID" --arg p2 "$PRODUCT2_ID" '{items: [{productId: $p1, quantity: 1}, {productId: $p2, quantity: 2}]}')"
cv_http POST /purchases "$CART_ONLY_BODY" -H "Authorization: Bearer $CUSTOMER_TOKEN"
CART_STATUS="$CV_HTTP_STATUS"
CART_RESP="$CV_HTTP_BODY"

MIXED_BODY="$(jq -n --arg p1 "$PRODUCT1_ID" --arg p2 "$PRODUCT2_ID" '{productId: $p1, quantity: 1, items: [{productId: $p2, quantity: 2}], productIds: [$p1, $p2]}')"
cv_http POST /purchases "$MIXED_BODY" -H "Authorization: Bearer $CUSTOMER_TOKEN"
MIXED_STATUS="$CV_HTTP_STATUS"
MIXED_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify no multi-item order is created and any purchase covers only one product" $LINENO
if [ "$CART_STATUS" -lt 400 ] || [ "$CART_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx rejection for multi-item cart payload got HTTP $CART_STATUS: $CART_RESP" $LINENO
fi

if [ "$MIXED_STATUS" != "201" ] && { [ "$MIXED_STATUS" -lt 400 ] || [ "$MIXED_STATUS" -ge 500 ]; }; then
  cv_fail "expected either HTTP 201 (single product only) or 4xx rejection for mixed payload got HTTP $MIXED_STATUS: $MIXED_RESP" $LINENO
fi

cv_http GET /purchases/me -H "Authorization: Bearer $CUSTOMER_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases/me got $CV_HTTP_STATUS" $LINENO
HISTORY="$CV_HTTP_BODY"

p2_purchases="$(printf '%s' "$HISTORY" | jq --arg p2 "$PRODUCT2_ID" '[.[] | select(.productId == $p2)] | length')"
[ "$p2_purchases" = "0" ] || cv_fail "expected 0 purchases for second product $PRODUCT2_ID got $p2_purchases: $HISTORY" $LINENO

has_multi_items="$(printf '%s' "$HISTORY" | jq '[.[] | select(has("items") or has("productIds"))] | length')"
[ "$has_multi_items" = "0" ] || cv_fail "expected no multi-item purchase records got $has_multi_items: $HISTORY" $LINENO

cv_http GET "/products/${PRODUCT2_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT2_ID} got $CV_HTTP_STATUS" $LINENO
p2_stock="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$p2_stock" = "5" ] || cv_fail "expected second product stock to remain 5 got '$p2_stock'" $LINENO

cv_http GET "/products/${PRODUCT1_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT1_ID} got $CV_HTTP_STATUS" $LINENO
p1_stock="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"

hist_count="$(printf '%s' "$HISTORY" | jq 'length')"
if [ "$MIXED_STATUS" = "201" ]; then
  [ "$hist_count" = "1" ] || cv_fail "expected exactly 1 single-product purchase in history got $hist_count: $HISTORY" $LINENO
  rec_pid="$(printf '%s' "$HISTORY" | jq -r '.[0].productId // empty')"
  rec_qty="$(printf '%s' "$HISTORY" | jq -r '.[0].quantity')"
  [ "$rec_pid" = "$PRODUCT1_ID" ] || cv_fail "expected recorded purchase productId '$PRODUCT1_ID' got '$rec_pid'" $LINENO
  [ "$rec_qty" = "1" ] || cv_fail "expected recorded purchase quantity 1 got '$rec_qty'" $LINENO
  [ "$p1_stock" = "4" ] || cv_fail "expected first product stock 4 got '$p1_stock'" $LINENO
else
  [ "$hist_count" = "0" ] || cv_fail "expected 0 purchases when both requests rejected got $hist_count: $HISTORY" $LINENO
  [ "$p1_stock" = "5" ] || cv_fail "expected first product stock to remain 5 got '$p1_stock'" $LINENO
fi

# Cleanup
cv_step Cleanup "remove created products and cascaded purchase records" $LINENO
if [ -n "$PRODUCT1_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT1_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi
if [ -n "$PRODUCT2_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT2_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_5"
