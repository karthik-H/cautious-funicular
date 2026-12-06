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
cv_step Given "sign in as an admin and prepare product details" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin
PROD_NAME="Catalog Widget ${CASE_SUFFIX}"
PROD_DESC="Durable widget created for api_25036642_1 ${CASE_SUFFIX}"

# When
cv_step When "admin creates a product with a name and description" $LINENO
CREATE_BODY="$(jq -n --arg name "$PROD_NAME" --arg description "$PROD_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
CREATE_STATUS="$CV_HTTP_STATUS"
CREATE_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify product is stored with name, description, and zero stock" $LINENO
[ "$CREATE_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /products got $CREATE_STATUS: $CREATE_RESP" $LINENO

PRODUCT_ID="$(printf '%s' "$CREATE_RESP" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "expected created product to include id, got: $CREATE_RESP" $LINENO

got_name="$(printf '%s' "$CREATE_RESP" | jq -r '.name // empty')"
got_desc="$(printf '%s' "$CREATE_RESP" | jq -r '.description // empty')"
got_qty="$(printf '%s' "$CREATE_RESP" | jq -r '.quantityAvailable')"
[ "$got_name" = "$PROD_NAME" ] || cv_fail "expected created name '$PROD_NAME' got '$got_name'" $LINENO
[ "$got_desc" = "$PROD_DESC" ] || cv_fail "expected created description '$PROD_DESC' got '$got_desc'" $LINENO
[ "$got_qty" = "0" ] || cv_fail "expected created quantityAvailable 0 got '$got_qty'" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO

view_name="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name // empty')"
view_desc="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.description // empty')"
view_qty="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$view_name" = "$PROD_NAME" ] || cv_fail "expected viewed name '$PROD_NAME' got '$view_name'" $LINENO
[ "$view_desc" = "$PROD_DESC" ] || cv_fail "expected viewed description '$PROD_DESC' got '$view_desc'" $LINENO
[ "$view_qty" = "0" ] || cv_fail "expected viewed quantityAvailable 0 got '$view_qty'" $LINENO

# Cleanup
cv_step Cleanup "remove created product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_1"
