#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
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
cv_step Given "sign in as an admin and create an in-stock product" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create product and restock to 10 units" $LINENO
CREATE_BODY="$(jq -n --arg name "Admin Blocked Item ${CASE_SUFFIX}" --arg description "Product admin must not buy ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "product creation returned no id" $LINENO

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":10}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin attempts to purchase 2 units of the in-stock product" $LINENO
BUY_BODY="$(jq -n --arg productId "$PRODUCT_ID" --argjson quantity 2 '{productId: $productId, quantity: $quantity}')"
cv_http POST /purchases "$BUY_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify admin purchase is refused, no purchase record is created, and stock is unchanged" $LINENO
if [ "$BUY_STATUS" -lt 400 ] || [ "$BUY_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal when admin attempts POST /purchases got HTTP $BUY_STATUS: $BUY_RESP" $LINENO
fi

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
stock_after="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$stock_after" = "10" ] || cv_fail "expected product stock to remain unchanged at 10 got '$stock_after'" $LINENO

cv_http GET /purchases -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $CV_HTTP_STATUS" $LINENO
prod_purchases="$(printf '%s' "$CV_HTTP_BODY" | jq --arg pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)] | length')"
[ "$prod_purchases" = "0" ] || cv_fail "expected 0 purchase records created for admin attempt got $prod_purchases: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "remove created product" $LINENO
if [ -n "$PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_8"
