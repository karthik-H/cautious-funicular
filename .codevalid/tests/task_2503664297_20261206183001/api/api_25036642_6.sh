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
cv_step Given "seed an existing product with known available quantity" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

PROD_NAME="Public Detail Product ${CASE_SUFFIX}"
PROD_DESC="Detailed public description ${CASE_SUFFIX}"

cv_prereq "create product and restock to 11 units" $LINENO
create_body="$(jq -n --arg name "$PROD_NAME" --arg description "$PROD_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$create_body" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create product: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "created product missing id" $LINENO

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":11}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "failed to restock product: HTTP $CV_HTTP_STATUS" $LINENO

# When
cv_step When "anonymous visitor requests details of the single product" $LINENO
cv_http GET "/products/${PRODUCT_ID}"
VIEW_STATUS="$CV_HTTP_STATUS"
VIEW_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify product name, description, and available quantity are returned" $LINENO
[ "$VIEW_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $VIEW_STATUS: $VIEW_BODY" $LINENO

got_id="$(printf '%s' "$VIEW_BODY" | jq -r '.id // empty')"
got_name="$(printf '%s' "$VIEW_BODY" | jq -r '.name // empty')"
got_desc="$(printf '%s' "$VIEW_BODY" | jq -r '.description // empty')"
got_qty="$(printf '%s' "$VIEW_BODY" | jq -r '.quantityAvailable')"

[ "$got_id" = "$PRODUCT_ID" ] || cv_fail "expected id '$PRODUCT_ID' got '$got_id'" $LINENO
[ "$got_name" = "$PROD_NAME" ] || cv_fail "expected name '$PROD_NAME' got '$got_name'" $LINENO
[ "$got_desc" = "$PROD_DESC" ] || cv_fail "expected description '$PROD_DESC' got '$got_desc'" $LINENO
[ "$got_qty" = "11" ] || cv_fail "expected quantityAvailable 11 got '$got_qty'" $LINENO

# Cleanup
cv_step Cleanup "remove seeded product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_6"
