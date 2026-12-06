#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
PROD_ZERO_ID=""
PROD_STOCKED_ID=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "sign in as admin and create products with zero and non-zero stock" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

ZERO_NAME="Overview Zero ${CASE_SUFFIX}"
STOCKED_NAME="Overview Stocked ${CASE_SUFFIX}"

cv_prereq "create newly created product with 0 stock" $LINENO
body_zero="$(jq -n --arg name "$ZERO_NAME" --arg description "Zero stock overview item ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$body_zero" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create zero-stock product: HTTP $CV_HTTP_STATUS" $LINENO
PROD_ZERO_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PROD_ZERO_ID" ] || cv_fail "zero-stock product id missing" $LINENO

cv_prereq "create stocked product and add 9 units" $LINENO
body_stocked="$(jq -n --arg name "$STOCKED_NAME" --arg description "Stocked overview item ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$body_stocked" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create stocked product: HTTP $CV_HTTP_STATUS" $LINENO
PROD_STOCKED_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PROD_STOCKED_ID" ] || cv_fail "stocked product id missing" $LINENO

cv_http POST "/inventory/${PROD_STOCKED_ID}/restock" '{"quantity":9}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "failed to restock product: HTTP $CV_HTTP_STATUS" $LINENO

# When
cv_step When "admin requests the full stock overview" $LINENO
cv_http GET /inventory -H "Authorization: Bearer $ADMIN_TOKEN"
INV_STATUS="$CV_HTTP_STATUS"
INV_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify stock overview lists every product with its current available quantity" $LINENO
[ "$INV_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /inventory got $INV_STATUS: $INV_BODY" $LINENO
printf '%s' "$INV_BODY" | jq -e 'type == "array"' >/dev/null 2>&1 \
  || cv_fail "expected JSON array from GET /inventory got: $INV_BODY" $LINENO

printf '%s' "$INV_BODY" | jq -e --arg id "$PROD_ZERO_ID" --arg name "$ZERO_NAME" \
  'any(.[]; .productId == $id and .quantity == 0 and .product.name == $name)' >/dev/null 2>&1 \
  || cv_fail "expected newly created zero-stock product ($PROD_ZERO_ID) with quantity 0 in GET /inventory" $LINENO

printf '%s' "$INV_BODY" | jq -e --arg id "$PROD_STOCKED_ID" --arg name "$STOCKED_NAME" \
  'any(.[]; .productId == $id and .quantity == 9 and .product.name == $name)' >/dev/null 2>&1 \
  || cv_fail "expected stocked product ($PROD_STOCKED_ID) with quantity 9 in GET /inventory" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS" $LINENO
PRODUCTS_BODY="$CV_HTTP_BODY"

jq -ne --argjson products "$PRODUCTS_BODY" --argjson inv "$INV_BODY" '
  ($inv | map({key: .productId, value: .quantity}) | from_entries) as $inv_map |
  all($products[]; ($inv_map[.id] != null) and ($inv_map[.id] == .quantityAvailable))
' >/dev/null 2>&1 \
  || cv_fail "stock overview does not include every catalog product with matching quantity" $LINENO

# Cleanup
cv_step Cleanup "remove created products" $LINENO
if [ -n "$PROD_ZERO_ID" ]; then
  cv_http DELETE "/products/${PROD_ZERO_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi
if [ -n "$PROD_STOCKED_ID" ]; then
  cv_http DELETE "/products/${PROD_STOCKED_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_14"
