#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUSTOMER_TOKEN=""
PRODUCT_ID=""
ORIG_NAME="Undeletable Product ${CASE_SUFFIX}"
ORIG_DESC="Must survive non-admin delete ${CASE_SUFFIX}"

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

register_customer() {
  local email="cust-del-${CASE_SUFFIX}@example.com"
  local body
  body="$(jq -n --arg name "Customer ${CASE_SUFFIX}" --arg email "$email" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
  cv_http POST /auth/register "$body"
  [ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  local role
  role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.role // empty')"
  [ "$role" = "CUSTOMER" ] || cv_fail "expected registered user role CUSTOMER got '$role'" $LINENO
  CUSTOMER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$CUSTOMER_TOKEN" ] || cv_fail "customer registration returned no token" $LINENO
}

# Given
cv_step Given "seed an admin-owned product and register a non-admin customer" $LINENO
cv_prereq "authenticate seeded admin and create product" $LINENO
login_admin
create_body="$(jq -n --arg name "$ORIG_NAME" --arg description "$ORIG_DESC" '{name: $name, description: $description}')"
cv_http POST /products "$create_body" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "failed to create product: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "created product missing id" $LINENO

cv_prereq "register non-admin customer" $LINENO
register_customer

# When
cv_step When "non-admin customer and anonymous visitor each attempt to delete the product" $LINENO
cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $CUSTOMER_TOKEN"
CUST_STATUS="$CV_HTTP_STATUS"
CUST_RESP="$CV_HTTP_BODY"

cv_http DELETE "/products/${PRODUCT_ID}"
ANON_STATUS="$CV_HTTP_STATUS"
ANON_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify both delete attempts were refused and the product still exists" $LINENO
if [ "$CUST_STATUS" -ge 200 ] && [ "$CUST_STATUS" -lt 300 ]; then
  cv_fail "non-admin customer was allowed to delete product (HTTP $CUST_STATUS): $CUST_RESP" $LINENO
fi
if [ "$ANON_STATUS" -ge 200 ] && [ "$ANON_STATUS" -lt 300 ]; then
  cv_fail "anonymous visitor was allowed to delete product (HTTP $ANON_STATUS): $ANON_RESP" $LINENO
fi

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e --arg id "$PRODUCT_ID" 'any(.[]; .id == $id)' >/dev/null 2>&1 \
  || cv_fail "product $PRODUCT_ID disappeared from product list after unauthorized delete" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected product $PRODUCT_ID to still be viewable, got HTTP $CV_HTTP_STATUS" $LINENO
got_name="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name // empty')"
[ "$got_name" = "$ORIG_NAME" ] || cv_fail "expected product name '$ORIG_NAME' got '$got_name'" $LINENO

# Cleanup
cv_step Cleanup "remove seeded product as admin" $LINENO
if [ -n "$PRODUCT_ID" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_11"
