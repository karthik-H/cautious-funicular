#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
PROD1_ID=""
PROD2_ID=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "seed two products with known available quantities" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

PROD1_NAME="List Item Zero ${CASE_SUFFIX}"
PROD1_DESC="Zero stock item ${CASE_SUFFIX}"
PROD2_NAME="List Item Stocked ${CASE_SUFFIX}"
PROD2_DESC="Stocked item ${CASE_SUFFIX}"

cv_prereq "create first product with 0 stock" $LINENO
body1="$(jq -n --arg name "$PROD1_NAME" --arg description "$PROD1_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$body1" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create product 1: HTTP $CV_HTTP_STATUS" $LINENO
PROD1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PROD1_ID" ] || cv_fail "product 1 id missing" $LINENO

cv_prereq "create second product and restock with 5 units" $LINENO
body2="$(jq -n --arg name "$PROD2_NAME" --arg description "$PROD2_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$body2" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create product 2: HTTP $CV_HTTP_STATUS" $LINENO
PROD2_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PROD2_ID" ] || cv_fail "product 2 id missing" $LINENO

cv_http POST "/inventory/${PROD2_ID}/restock" '{"quantity":5}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "failed to restock product 2: HTTP $CV_HTTP_STATUS" $LINENO

# When
cv_step When "anonymous visitor requests the product list without signing in" $LINENO
cv_http GET /products
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify product list is returned with name, description, and available quantity" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $LIST_STATUS: $LIST_BODY" $LINENO
printf '%s' "$LIST_BODY" | jq -e 'type == "array"' >/dev/null 2>&1 \
  || cv_fail "expected JSON array from GET /products got: $LIST_BODY" $LINENO

printf '%s' "$LIST_BODY" | jq -e 'all(.[]; (.name | type == "string") and (.description | type == "string") and (.quantityAvailable | type == "number"))' >/dev/null 2>&1 \
  || cv_fail "expected every product in list to have name, description, and quantityAvailable" $LINENO

printf '%s' "$LIST_BODY" | jq -e --arg id "$PROD1_ID" --arg name "$PROD1_NAME" --arg desc "$PROD1_DESC" \
  'any(.[]; .id == $id and .name == $name and .description == $desc and .quantityAvailable == 0)' >/dev/null 2>&1 \
  || cv_fail "expected product 1 ($PROD1_ID) with quantityAvailable 0 in list" $LINENO

printf '%s' "$LIST_BODY" | jq -e --arg id "$PROD2_ID" --arg name "$PROD2_NAME" --arg desc "$PROD2_DESC" \
  'any(.[]; .id == $id and .name == $name and .description == $desc and .quantityAvailable == 5)' >/dev/null 2>&1 \
  || cv_fail "expected product 2 ($PROD2_ID) with quantityAvailable 5 in list" $LINENO

# Cleanup
cv_step Cleanup "remove seeded products" $LINENO
if [ -n "$PROD1_ID" ]; then
  cv_http DELETE "/products/${PROD1_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi
if [ -n "$PROD2_ID" ]; then
  cv_http DELETE "/products/${PROD2_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_5"
