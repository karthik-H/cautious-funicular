#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CALLER_TOKEN=""
CALLER_ID=""
TARGET_TOKEN=""
TARGET_ID=""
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
cv_step Given "create a stocked product and register both calling customer and another customer" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create and stock a product with 10 units" $LINENO
CREATE_BODY="$(jq -n --arg name "Impersonation Item ${CASE_SUFFIX}" --arg description "Owner spoof test ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed: HTTP $CV_HTTP_STATUS" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "product creation returned no id" $LINENO

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":10}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed: HTTP $CV_HTTP_STATUS" $LINENO

cv_prereq "register calling customer" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Caller Buyer ${CASE_SUFFIX}" --arg email "caller-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "caller registration failed: HTTP $CV_HTTP_STATUS" $LINENO
CALLER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CALLER_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CALLER_TOKEN" ] && [ -n "$CALLER_ID" ] || cv_fail "caller missing token or id" $LINENO

cv_prereq "register target customer whose userId will be supplied in request body" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Target Buyer ${CASE_SUFFIX}" --arg email "target-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "target registration failed: HTTP $CV_HTTP_STATUS" $LINENO
TARGET_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
TARGET_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$TARGET_TOKEN" ] && [ -n "$TARGET_ID" ] || cv_fail "target missing token or id" $LINENO

# When
cv_step When "calling customer submits a purchase while supplying the other customer as userId" $LINENO
SPOOF_BODY="$(jq -n --arg productId "$PRODUCT_ID" --argjson quantity 2 --arg userId "$TARGET_ID" '{productId: $productId, quantity: $quantity, userId: $userId}')"
cv_http POST /purchases "$SPOOF_BODY" -H "Authorization: Bearer $CALLER_TOKEN"
BUY_STATUS="$CV_HTTP_STATUS"
BUY_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify purchase belongs to calling customer if created and never appears in target customer's history" $LINENO
if [ "$BUY_STATUS" = "201" ]; then
  PURCHASE_ID="$(printf '%s' "$BUY_RESP" | jq -r '.id // empty')"
  got_uid="$(printf '%s' "$BUY_RESP" | jq -r '.userId // empty')"
  [ "$got_uid" = "$CALLER_ID" ] || cv_fail "expected created purchase to belong to caller '$CALLER_ID' got '$got_uid' (target was '$TARGET_ID')" $LINENO

  cv_http GET /purchases/me -H "Authorization: Bearer $CALLER_TOKEN"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from caller GET /purchases/me got $CV_HTTP_STATUS" $LINENO
  caller_match="$(printf '%s' "$CV_HTTP_BODY" | jq --arg id "$PURCHASE_ID" --arg uid "$CALLER_ID" '[.[] | select(.id == $id and .userId == $uid)] | length')"
  [ "$caller_match" = "1" ] || cv_fail "expected purchase $PURCHASE_ID in caller's history got $caller_match" $LINENO
elif [ "$BUY_STATUS" -lt 400 ] || [ "$BUY_STATUS" -ge 500 ]; then
  cv_fail "expected HTTP 201 (assigned to caller) or 4xx rejection got HTTP $BUY_STATUS: $BUY_RESP" $LINENO
fi

cv_http GET /purchases/me -H "Authorization: Bearer $TARGET_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from target GET /purchases/me got $CV_HTTP_STATUS" $LINENO
target_count="$(printf '%s' "$CV_HTTP_BODY" | jq 'length')"
[ "$target_count" = "0" ] || cv_fail "target customer's history unexpectedly contains $target_count purchase(s): $CV_HTTP_BODY" $LINENO

cv_http GET /purchases -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $CV_HTTP_STATUS" $LINENO
target_attributed="$(printf '%s' "$CV_HTTP_BODY" | jq --arg pid "$PRODUCT_ID" --arg tid "$TARGET_ID" '[.[] | select(.productId == $pid and .userId == $tid)] | length')"
[ "$target_attributed" = "0" ] || cv_fail "found $target_attributed purchase(s) recorded under target user $TARGET_ID" $LINENO

# Cleanup
cv_step Cleanup "remove created product and cascaded purchase records" $LINENO
if [ -n "$PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_11"
