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
cv_step Given "sign in as admin and create an existing product to delete" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create product" $LINENO
create_body="$(jq -n --arg name "Delete Target ${CASE_SUFFIX}" --arg description "Will be deleted ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$create_body" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create product: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "created product missing id" $LINENO

# When
cv_step When "admin deletes the product" $LINENO
cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
DEL_STATUS="$CV_HTTP_STATUS"

# Then
cv_step Then "verify product is removed from product list and single-product view" $LINENO
[ "$DEL_STATUS" = "204" ] || cv_fail "expected HTTP 204 from DELETE /products/${PRODUCT_ID} got $DEL_STATUS" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS" $LINENO
if printf '%s' "$CV_HTTP_BODY" | jq -e --arg id "$PRODUCT_ID" 'any(.[]; .id == $id)' >/dev/null 2>&1; then
  cv_fail "deleted product $PRODUCT_ID still appears in GET /products" $LINENO
fi

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "404" ] || cv_fail "expected HTTP 404 from GET /products/${PRODUCT_ID} after deletion got $CV_HTTP_STATUS" $LINENO

# Cleanup
cv_step Cleanup "product already deleted by test" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_8"
