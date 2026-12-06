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

register_customer() {
  local name="$1" email="$2" password="$3" body
  body="$(jq -n --arg name "$name" --arg email "$email" --arg password "$password" '{name: $name, email: $email, password: $password}')"
  cv_http POST /auth/register "$body"
  [ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  CUSTOMER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$CUSTOMER_TOKEN" ] || cv_fail "customer registration returned no token" $LINENO
}

# Given
cv_step Given "create a product with 3 units in stock and register a customer" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create product and restock to 3" $LINENO
CREATE_BODY="$(jq -n --arg name "Limited Item ${CASE_SUFFIX}" --arg description "Insufficient stock test ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "product creation returned no id" $LINENO

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":3}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register customer account" $LINENO
register_customer "Overstock Buyer ${CASE_SUFFIX}" "overstock-${CASE_SUFFIX}@example.com" "Password123!"

# When
cv_step When "customer requests 4 units, one more than the 3 available" $LINENO
BUY_BODY="$(jq -n --arg productId "$PRODUCT_ID" --argjson quantity 4 '{productId: $productId, quantity: $quantity}')"
cv_http POST /purchases "$BUY_BODY" -H "Authorization: Bearer $CUSTOMER_TOKEN"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify 409 Insufficient stock rejection, no purchase created, and stock unchanged" $LINENO
[ "$BUY_STATUS" = "409" ] || cv_fail "expected HTTP 409 for insufficient stock got $BUY_STATUS: $BUY_RESP" $LINENO

err_code="$(printf '%s' "$BUY_RESP" | jq -r '.error.code // empty')"
err_msg="$(printf '%s' "$BUY_RESP" | jq -r '.error.message // empty')"
[ "$err_code" = "INSUFFICIENT_STOCK" ] || cv_fail "expected error.code 'INSUFFICIENT_STOCK' got '$err_code' (body: $BUY_RESP)" $LINENO
[ -n "$err_msg" ] || cv_fail "expected non-empty error.message, got: $BUY_RESP" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
stock_after="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$stock_after" = "3" ] || cv_fail "expected stock to remain 3 got '$stock_after'" $LINENO

cv_http GET /purchases/me -H "Authorization: Bearer $CUSTOMER_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases/me got $CV_HTTP_STATUS" $LINENO
my_count="$(printf '%s' "$CV_HTTP_BODY" | jq 'length')"
[ "$my_count" = "0" ] || cv_fail "expected 0 purchases in customer history got $my_count: $CV_HTTP_BODY" $LINENO

cv_http GET /purchases -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $CV_HTTP_STATUS" $LINENO
prod_purchases="$(printf '%s' "$CV_HTTP_BODY" | jq --arg pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)] | length')"
[ "$prod_purchases" = "0" ] || cv_fail "expected 0 purchases recorded for product $PRODUCT_ID got $prod_purchases" $LINENO

# Cleanup
cv_step Cleanup "remove created product" $LINENO
if [ -n "$PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_3"
