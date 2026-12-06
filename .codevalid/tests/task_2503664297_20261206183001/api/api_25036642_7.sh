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
cv_step Given "sign in as admin and create an existing product to edit" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

ORIG_NAME="Original Product ${CASE_SUFFIX}"
ORIG_DESC="Original description ${CASE_SUFFIX}"
NEW_NAME="Updated Product ${CASE_SUFFIX}"
NEW_DESC="Updated description ${CASE_SUFFIX}"

cv_prereq "create initial product" $LINENO
create_body="$(jq -n --arg name "$ORIG_NAME" --arg description "$ORIG_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$create_body" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create product: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "created product missing id" $LINENO

# When
cv_step When "admin edits the product's name and description" $LINENO
PATCH_BODY="$(jq -n --arg name "$NEW_NAME" --arg description "$NEW_DESC" '{name: $name, description: $description}')"
cv_http PATCH "/products/${PRODUCT_ID}" "$PATCH_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
PATCH_STATUS="$CV_HTTP_STATUS"
PATCH_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify viewing the product afterwards shows the updated name and description" $LINENO
[ "$PATCH_STATUS" = "200" ] || cv_fail "expected HTTP 200 from PATCH /products/${PRODUCT_ID} got $PATCH_STATUS: $PATCH_RESP" $LINENO

patch_name="$(printf '%s' "$PATCH_RESP" | jq -r '.name // empty')"
patch_desc="$(printf '%s' "$PATCH_RESP" | jq -r '.description // empty')"
[ "$patch_name" = "$NEW_NAME" ] || cv_fail "expected PATCH response name '$NEW_NAME' got '$patch_name'" $LINENO
[ "$patch_desc" = "$NEW_DESC" ] || cv_fail "expected PATCH response description '$NEW_DESC' got '$patch_desc'" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO

view_name="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name // empty')"
view_desc="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.description // empty')"
[ "$view_name" = "$NEW_NAME" ] || cv_fail "expected viewed name '$NEW_NAME' got '$view_name'" $LINENO
[ "$view_desc" = "$NEW_DESC" ] || cv_fail "expected viewed description '$NEW_DESC' got '$view_desc'" $LINENO

# Cleanup
cv_step Cleanup "remove updated product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_7"
