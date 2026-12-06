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
cv_step Given "sign in as admin and create a product with initial stock of 4" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create product and restock to 4 units" $LINENO
create_body="$(jq -n --arg name "Invalid Restock Target ${CASE_SUFFIX}" --arg description "Testing invalid restock values ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$create_body" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create product: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "created product missing id" $LINENO

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":4}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "failed to seed initial stock: HTTP $CV_HTTP_STATUS" $LINENO

# When
cv_step When "admin attempts to restock with 0, negative, and fractional quantities" $LINENO
cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":0}' -H "Authorization: Bearer $ADMIN_TOKEN"
ZERO_STATUS="$CV_HTTP_STATUS"
ZERO_BODY="$CV_HTTP_BODY"

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":-3}' -H "Authorization: Bearer $ADMIN_TOKEN"
NEG_STATUS="$CV_HTTP_STATUS"
NEG_BODY="$CV_HTTP_BODY"

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":2.5}' -H "Authorization: Bearer $ADMIN_TOKEN"
FRAC_STATUS="$CV_HTTP_STATUS"
FRAC_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify each invalid restock is refused and available quantity remains 4" $LINENO
[ "$ZERO_STATUS" = "400" ] || cv_fail "expected HTTP 400 for quantity 0, got $ZERO_STATUS: $ZERO_BODY" $LINENO
[ "$NEG_STATUS" = "400" ] || cv_fail "expected HTTP 400 for negative quantity, got $NEG_STATUS: $NEG_BODY" $LINENO
[ "$FRAC_STATUS" = "400" ] || cv_fail "expected HTTP 400 for fractional quantity, got $FRAC_STATUS: $FRAC_BODY" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
qty_after="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$qty_after" = "4" ] || cv_fail "expected quantityAvailable to remain 4 got '$qty_after'" $LINENO

# Cleanup
cv_step Cleanup "remove seeded product" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_13"
