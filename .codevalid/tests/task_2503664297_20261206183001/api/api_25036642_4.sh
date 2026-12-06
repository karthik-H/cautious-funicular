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
cv_step Given "sign in as admin and prepare a product creation request containing a price" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin
PROD_NAME="No Price Product ${CASE_SUFFIX}"
PROD_DESC="Products must carry no price ${CASE_SUFFIX}"

# When
cv_step When "admin creates a product and includes a price field in the request" $LINENO
CREATE_BODY="$(jq -n --arg name "$PROD_NAME" --arg description "$PROD_DESC" \
  '{name: $name, description: $description, price: 29.99}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify neither single-product view nor product list shows a price" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /products got $CREATE_STATUS: $CREATE_RESP" $LINENO
PRODUCT_ID="$(printf '%s' "$CREATE_RESP" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected created product to include id" $LINENO

created_has_price="$(printf '%s' "$CREATE_RESP" | jq -r 'has("price")')"
[ "$created_has_price" = "false" ] || cv_fail "creation response unexpectedly includes price: $CREATE_RESP" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
single_has_price="$(printf '%s' "$CV_HTTP_BODY" | jq -r 'has("price")')"
[ "$single_has_price" = "false" ] || cv_fail "single-product view unexpectedly includes price: $CV_HTTP_BODY" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --arg id "$PRODUCT_ID" 'any(.[]; .id == $id and (has("price") | not))' >/dev/null 2>&1 \
  || cv_fail "product list either omitted product $PRODUCT_ID or included a price field" $LINENO

# Cleanup
cv_step Cleanup "remove created product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_4"
