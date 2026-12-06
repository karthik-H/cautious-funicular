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
PRODUCT_ID=""
PRODUCT_NAME="Purchase Widget ${CASE_SUFFIX}"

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
  CUSTOMER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
  [ -n "$CUSTOMER_TOKEN" ] || cv_fail "customer registration returned no token" $LINENO
  [ -n "$CUSTOMER_ID" ] || cv_fail "customer registration returned no user.id" $LINENO
}

create_stocked_product() {
  local name="$1" desc="$2" stock="$3" body
  body="$(jq -n --arg name "$name" --arg description "$desc" '{name: $name, description: $description}')"
  cv_http POST /products "$body" -H "Authorization: Bearer $ADMIN_TOKEN"
  [ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
  [ -n "$PRODUCT_ID" ] || cv_fail "product creation returned no id" $LINENO

  body="$(jq -n --argjson quantity "$stock" '{quantity: $quantity}')"
  cv_http POST "/inventory/${PRODUCT_ID}/restock" "$body" -H "Authorization: Bearer $ADMIN_TOKEN"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
}

# Given
cv_step Given "create a stocked product and register a customer" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create product with 10 units in stock" $LINENO
create_stocked_product "$PRODUCT_NAME" "Stocked item for api_66346942_1 ${CASE_SUFFIX}" 10

cv_prereq "register customer account" $LINENO
register_customer "Buyer One ${CASE_SUFFIX}" "buyer1-${CASE_SUFFIX}@example.com" "Password123!"

# When
cv_step When "customer purchases 4 units of the product" $LINENO
BUY_BODY="$(jq -n --arg productId "$PRODUCT_ID" --argjson quantity 4 '{productId: $productId, quantity: $quantity}')"
cv_http POST /purchases "$BUY_BODY" -H "Authorization: Bearer $CUSTOMER_TOKEN"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_BODY_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify purchase succeeded, record is stored, and stock is reduced by 4" $LINENO
[ "$BUY_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /purchases got $BUY_STATUS: $BUY_BODY_RESP" $LINENO

PURCHASE_ID="$(printf '%s' "$BUY_BODY_RESP" | jq -r '.id // empty')"
[ -n "$PURCHASE_ID" ] || cv_fail "expected purchase response to include id, got: $BUY_BODY_RESP" $LINENO

got_user="$(printf '%s' "$BUY_BODY_RESP" | jq -r '.userId // empty')"
got_prod="$(printf '%s' "$BUY_BODY_RESP" | jq -r '.productId // empty')"
got_qty="$(printf '%s' "$BUY_BODY_RESP" | jq -r '.quantity')"
got_created="$(printf '%s' "$BUY_BODY_RESP" | jq -r '.createdAt // empty')"

[ "$got_user" = "$CUSTOMER_ID" ] || cv_fail "expected purchase userId '$CUSTOMER_ID' got '$got_user'" $LINENO
[ "$got_prod" = "$PRODUCT_ID" ] || cv_fail "expected purchase productId '$PRODUCT_ID' got '$got_prod'" $LINENO
[ "$got_qty" = "4" ] || cv_fail "expected purchase quantity 4 got '$got_qty'" $LINENO
[ -n "$got_created" ] || cv_fail "expected purchase createdAt to be present, got: $BUY_BODY_RESP" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
remaining_stock="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$remaining_stock" = "6" ] || cv_fail "expected remaining stock 6 (10 - 4) got '$remaining_stock'" $LINENO

cv_http GET /purchases/me -H "Authorization: Bearer $CUSTOMER_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases/me got $CV_HTTP_STATUS" $LINENO
stored_match="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg id "$PURCHASE_ID" --arg uid "$CUSTOMER_ID" --arg pid "$PRODUCT_ID" '[.[] | select(.id == $id and .userId == $uid and .productId == $pid and .quantity == 4)] | length')"
[ "$stored_match" = "1" ] || cv_fail "expected 1 matching purchase record in GET /purchases/me got $stored_match: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "remove created product and cascaded purchase records" $LINENO
if [ -n "$PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_1"
