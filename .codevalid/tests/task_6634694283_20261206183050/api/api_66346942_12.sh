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
PRODUCT_ID=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "create a product with 10 units in stock and register a customer" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create product and restock to 10 units" $LINENO
CREATE_BODY="$(jq -n --arg name "Stock Integrity Item ${CASE_SUFFIX}" --arg description "Non-positive quantity test ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "product creation returned no id" $LINENO

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":10}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed: HTTP $CV_HTTP_STATUS" $LINENO

cv_prereq "register customer account" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Negative Qty Tester ${CASE_SUFFIX}" --arg email "negqty-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed: HTTP $CV_HTTP_STATUS" $LINENO
CUSTOMER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$CUSTOMER_TOKEN" ] || cv_fail "customer missing token" $LINENO

# When
cv_step When "customer attempts to purchase zero and negative quantities" $LINENO
ZERO_BODY="$(jq -n --arg productId "$PRODUCT_ID" --argjson quantity 0 '{productId: $productId, quantity: $quantity}')"
cv_http POST /purchases "$ZERO_BODY" -H "Authorization: Bearer $CUSTOMER_TOKEN"
ZERO_STATUS="$CV_HTTP_STATUS"
ZERO_RESP="$CV_HTTP_BODY"

NEG_BODY="$(jq -n --arg productId "$PRODUCT_ID" --argjson quantity -5 '{productId: $productId, quantity: $quantity}')"
cv_http POST /purchases "$NEG_BODY" -H "Authorization: Bearer $CUSTOMER_TOKEN"
NEG_STATUS="$CV_HTTP_STATUS"
NEG_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify both requests are rejected, no purchase is recorded, and stock remains unchanged at 10" $LINENO
if [ "$ZERO_STATUS" -lt 400 ] || [ "$ZERO_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal for quantity 0 purchase got HTTP $ZERO_STATUS: $ZERO_RESP" $LINENO
fi

if [ "$NEG_STATUS" -lt 400 ] || [ "$NEG_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal for negative quantity (-5) purchase got HTTP $NEG_STATUS: $NEG_RESP" $LINENO
fi

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
stock_after="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$stock_after" = "10" ] || cv_fail "expected product stock to remain unchanged at 10 got '$stock_after'" $LINENO

cv_http GET /purchases/me -H "Authorization: Bearer $CUSTOMER_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases/me got $CV_HTTP_STATUS" $LINENO
my_count="$(printf '%s' "$CV_HTTP_BODY" | jq 'length')"
[ "$my_count" = "0" ] || cv_fail "expected 0 purchases recorded in customer history got $my_count: $CV_HTTP_BODY" $LINENO

cv_http GET /purchases -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $CV_HTTP_STATUS" $LINENO
prod_purchases="$(printf '%s' "$CV_HTTP_BODY" | jq --arg pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)] | length')"
[ "$prod_purchases" = "0" ] || cv_fail "expected 0 purchases recorded for product $PRODUCT_ID got $prod_purchases" $LINENO

# Cleanup
cv_step Cleanup "remove created product" $LINENO
if [ -n "$PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_12"
