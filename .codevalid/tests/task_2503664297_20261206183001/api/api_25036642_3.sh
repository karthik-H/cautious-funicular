#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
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
cv_step Given "sign in as admin and prepare a product creation request with non-zero quantity" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin
PROD_NAME="Ignored Qty Product ${CASE_SUFFIX}"
PROD_DESC="Initial quantity must be ignored ${CASE_SUFFIX}"

# When
cv_step When "admin creates a product while supplying non-zero initial quantity fields" $LINENO
CREATE_BODY="$(jq -n --arg name "$PROD_NAME" --arg description "$PROD_DESC" \
  '{name: $name, description: $description, quantityAvailable: 42, quantity: 42}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify the product's available quantity is still 0" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /products got $CREATE_STATUS: $CREATE_RESP" $LINENO
PRODUCT_ID="$(printf '%s' "$CREATE_RESP" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected product id in creation response" $LINENO

created_qty="$(printf '%s' "$CREATE_RESP" | jq -r '.quantityAvailable')"
[ "$created_qty" = "0" ] || cv_fail "expected created quantityAvailable 0 got '$created_qty'" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
viewed_qty="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$viewed_qty" = "0" ] || cv_fail "expected viewed quantityAvailable 0 got '$viewed_qty'" $LINENO

cv_http GET /inventory -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /inventory got $CV_HTTP_STATUS" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --arg id "$PRODUCT_ID" 'any(.[]; .productId == $id and .quantity == 0)' >/dev/null 2>&1 \
  || cv_fail "expected inventory overview quantity 0 for product $PRODUCT_ID" $LINENO

# Cleanup
cv_step Cleanup "remove created product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_3"
