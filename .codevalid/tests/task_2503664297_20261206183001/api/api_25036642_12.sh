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
cv_step Given "sign in as admin and create a product starting with 0 stock" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create product with 0 stock" $LINENO
create_body="$(jq -n --arg name "Restock Target ${CASE_SUFFIX}" --arg description "Starts with zero stock ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$create_body" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create product: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "created product missing id" $LINENO

initial_qty="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$initial_qty" = "0" ] || cv_fail "expected initial quantityAvailable 0 got $initial_qty" $LINENO

# When
cv_step When "admin adds stock twice to the product's inventory" $LINENO
cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":7}' -H "Authorization: Bearer $ADMIN_TOKEN"
FIRST_STATUS="$CV_HTTP_STATUS"
FIRST_BODY="$CV_HTTP_BODY"

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":5}' -H "Authorization: Bearer $ADMIN_TOKEN"
SECOND_STATUS="$CV_HTTP_STATUS"
SECOND_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify product's available quantity equals total stock added" $LINENO
[ "$FIRST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from first restock got $FIRST_STATUS: $FIRST_BODY" $LINENO
first_qty="$(printf '%s' "$FIRST_BODY" | jq -r '.quantity')"
[ "$first_qty" = "7" ] || cv_fail "expected quantity 7 after first restock got '$first_qty'" $LINENO

[ "$SECOND_STATUS" = "200" ] || cv_fail "expected HTTP 200 from second restock got $SECOND_STATUS: $SECOND_BODY" $LINENO
second_qty="$(printf '%s' "$SECOND_BODY" | jq -r '.quantity')"
[ "$second_qty" = "12" ] || cv_fail "expected quantity 12 after second restock got '$second_qty'" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
view_qty="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$view_qty" = "12" ] || cv_fail "expected viewed quantityAvailable 12 got '$view_qty'" $LINENO

# Cleanup
cv_step Cleanup "remove created product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_12"
