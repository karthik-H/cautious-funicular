#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
OWNER_TOKEN=""
OWNER_ID=""
OWNER_EMAIL="owner-${CASE_SUFFIX}@example.com"
ATTACKER_TOKEN=""
PRODUCT_ID=""
OWNER_PURCHASE_ID=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "create a purchase by one customer and register another customer" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create and stock a product" $LINENO
CREATE_BODY="$(jq -n --arg name "Private Purchase Item ${CASE_SUFFIX}" --arg description "Item for api_66346942_9 ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "product creation returned no id" $LINENO

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":10}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed: HTTP $CV_HTTP_STATUS" $LINENO

cv_prereq "register owner customer and record a purchase" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Owner Customer ${CASE_SUFFIX}" --arg email "$OWNER_EMAIL" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "owner registration failed: HTTP $CV_HTTP_STATUS" $LINENO
OWNER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
OWNER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$OWNER_TOKEN" ] && [ -n "$OWNER_ID" ] || cv_fail "owner missing token or id" $LINENO

cv_http POST /purchases "$(jq -n --arg pid "$PRODUCT_ID" '{productId: $pid, quantity: 2}')" -H "Authorization: Bearer $OWNER_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "owner purchase failed: HTTP $CV_HTTP_STATUS" $LINENO
OWNER_PURCHASE_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$OWNER_PURCHASE_ID" ] || cv_fail "owner purchase missing id" $LINENO

cv_prereq "register non-admin customer who will attempt to list all purchases" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Snooping Customer ${CASE_SUFFIX}" --arg email "snoop-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "attacker registration failed: HTTP $CV_HTTP_STATUS" $LINENO
ATTACKER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ATTACKER_TOKEN" ] || cv_fail "attacker missing token" $LINENO

# When
cv_step When "non-admin customer requests the admin-only list of all purchases" $LINENO
cv_http GET /purchases -H "Authorization: Bearer $ATTACKER_TOKEN"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify request is refused and no other customer's purchase data is returned" $LINENO
if [ "$LIST_STATUS" -lt 400 ] || [ "$LIST_STATUS" -ge 500 ]; then
  cv_fail "expected 4xx refusal when customer requests GET /purchases got HTTP $LIST_STATUS: $LIST_BODY" $LINENO
fi

if printf '%s' "$LIST_BODY" | grep -Fq "$OWNER_PURCHASE_ID"; then
  cv_fail "response leaked another customer's purchase id $OWNER_PURCHASE_ID: $LIST_BODY" $LINENO
fi
if printf '%s' "$LIST_BODY" | grep -Fq "$OWNER_ID"; then
  cv_fail "response leaked another customer's user id $OWNER_ID: $LIST_BODY" $LINENO
fi
if printf '%s' "$LIST_BODY" | grep -Fq "$OWNER_EMAIL"; then
  cv_fail "response leaked another customer's email $OWNER_EMAIL: $LIST_BODY" $LINENO
fi

# Cleanup
cv_step Cleanup "remove created product and cascaded purchase records" $LINENO
if [ -n "$PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_9"
