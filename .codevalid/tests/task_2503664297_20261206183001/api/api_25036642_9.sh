#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

CUSTOMER_TOKEN=""
BASELINE_IDS=""
CUST_PROD_NAME="Unauthorized Customer Product ${CASE_SUFFIX}"
ANON_PROD_NAME="Unauthorized Anonymous Product ${CASE_SUFFIX}"

register_customer() {
  local email="cust-create-${CASE_SUFFIX}@example.com"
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
cv_step Given "register a non-admin customer and capture the baseline product list" $LINENO
cv_prereq "register non-admin customer" $LINENO
register_customer

cv_prereq "read baseline product ids" $LINENO
cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "failed to read baseline products: HTTP $CV_HTTP_STATUS" $LINENO
BASELINE_IDS="$(printf '%s' "$CV_HTTP_BODY" | jq -c '[.[].id] | sort')"

# When
cv_step When "non-admin customer and anonymous visitor each attempt to create a product" $LINENO
CUST_BODY="$(jq -n --arg name "$CUST_PROD_NAME" --arg description "Should be refused" '{name: $name, description: $description}')"
cv_http POST /products "$CUST_BODY" -H "Authorization: Bearer $CUSTOMER_TOKEN"
CUST_STATUS="$CV_HTTP_STATUS"
CUST_RESP="$CV_HTTP_BODY"

ANON_BODY="$(jq -n --arg name "$ANON_PROD_NAME" --arg description "Should be refused" '{name: $name, description: $description}')"
cv_http POST /products "$ANON_BODY"
ANON_STATUS="$CV_HTTP_STATUS"
ANON_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify neither attempt succeeded and the product list is unchanged" $LINENO
if [ "$CUST_STATUS" -ge 200 ] && [ "$CUST_STATUS" -lt 300 ]; then
  cv_fail "non-admin customer was allowed to create a product (HTTP $CUST_STATUS): $CUST_RESP" $LINENO
fi
if [ "$ANON_STATUS" -ge 200 ] && [ "$ANON_STATUS" -lt 300 ]; then
  cv_fail "anonymous visitor was allowed to create a product (HTTP $ANON_STATUS): $ANON_RESP" $LINENO
fi

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS" $LINENO

if printf '%s' "$CV_HTTP_BODY" | jq -e --arg n1 "$CUST_PROD_NAME" --arg n2 "$ANON_PROD_NAME" 'any(.[]; .name == $n1 or .name == $n2)' >/dev/null 2>&1; then
  cv_fail "unauthorized product appeared in GET /products" $LINENO
fi

AFTER_IDS="$(printf '%s' "$CV_HTTP_BODY" | jq -c '[.[].id] | sort')"
[ "$AFTER_IDS" = "$BASELINE_IDS" ] || cv_fail "product list changed after unauthorized creation attempts: before=$BASELINE_IDS after=$AFTER_IDS" $LINENO

# Cleanup
cv_step Cleanup "no products were created" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_9"
