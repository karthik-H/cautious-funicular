#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUST1_TOKEN=""
CUST1_ID=""
CUST2_TOKEN=""
CUST2_ID=""
PRODUCT1_ID=""
PRODUCT2_ID=""
PRODUCT1_NAME="Admin View Lamp ${CASE_SUFFIX}"
PRODUCT2_NAME="Admin View Stand ${CASE_SUFFIX}"
PURCHASE1_ID=""
PURCHASE2_ID=""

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
cv_step Given "create products and have two different customers make purchases" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create and stock two products" $LINENO
create_stocked_product "$PRODUCT1_NAME" "First product for admin list ${CASE_SUFFIX}" 10
PRODUCT1_ID="$CREATED_PRODUCT_ID"
create_stocked_product "$PRODUCT2_NAME" "Second product for admin list ${CASE_SUFFIX}" 10
PRODUCT2_ID="$CREATED_PRODUCT_ID"

cv_prereq "register customer 1" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Buyer One ${CASE_SUFFIX}" --arg email "all1-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer 1 registration failed: HTTP $CV_HTTP_STATUS" $LINENO
CUST1_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST1_TOKEN" ] && [ -n "$CUST1_ID" ] || cv_fail "customer 1 missing token or id" $LINENO

cv_prereq "register customer 2" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Buyer Two ${CASE_SUFFIX}" --arg email "all2-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer 2 registration failed: HTTP $CV_HTTP_STATUS" $LINENO
CUST2_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST2_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST2_TOKEN" ] && [ -n "$CUST2_ID" ] || cv_fail "customer 2 missing token or id" $LINENO

cv_prereq "record purchase for customer 1" $LINENO
cv_http POST /purchases "$(jq -n --arg pid "$PRODUCT1_ID" '{productId: $pid, quantity: 2}')" -H "Authorization: Bearer $CUST1_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer 1 purchase failed: HTTP $CV_HTTP_STATUS" $LINENO
PURCHASE1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"

cv_prereq "record purchase for customer 2" $LINENO
cv_http POST /purchases "$(jq -n --arg pid "$PRODUCT2_ID" '{productId: $pid, quantity: 4}')" -H "Authorization: Bearer $CUST2_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer 2 purchase failed: HTTP $CV_HTTP_STATUS" $LINENO
PURCHASE2_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"

# When
cv_step When "admin requests the list of all purchases" $LINENO
cv_http GET /purchases -H "Authorization: Bearer $ADMIN_TOKEN"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify purchases from every customer are returned" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $LIST_STATUS: $LIST_BODY" $LINENO

match1="$(printf '%s' "$LIST_BODY" | jq --arg id "$PURCHASE1_ID" --arg uid "$CUST1_ID" --arg pid "$PRODUCT1_ID" --arg pname "$PRODUCT1_NAME" '[.[] | select(.id == $id and .userId == $uid and .productId == $pid and .quantity == 2 and (.createdAt | type == "string" and length > 0) and .product.name == $pname and .user.id == $uid)] | length')"
[ "$match1" = "1" ] || cv_fail "expected customer 1 purchase ($PURCHASE1_ID) in admin purchase list: $LIST_BODY" $LINENO

match2="$(printf '%s' "$LIST_BODY" | jq --arg id "$PURCHASE2_ID" --arg uid "$CUST2_ID" --arg pid "$PRODUCT2_ID" --arg pname "$PRODUCT2_NAME" '[.[] | select(.id == $id and .userId == $uid and .productId == $pid and .quantity == 4 and (.createdAt | type == "string" and length > 0) and .product.name == $pname and .user.id == $uid)] | length')"
[ "$match2" = "1" ] || cv_fail "expected customer 2 purchase ($PURCHASE2_ID) in admin purchase list: $LIST_BODY" $LINENO

# Cleanup
cv_step Cleanup "remove created products and cascaded purchase records" $LINENO
if [ -n "$PRODUCT1_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT1_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi
if [ -n "$PRODUCT2_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT2_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_7"
