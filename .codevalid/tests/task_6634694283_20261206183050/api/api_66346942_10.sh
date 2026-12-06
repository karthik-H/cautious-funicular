#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUST_A_TOKEN=""
CUST_A_ID=""
CUST_B_TOKEN=""
CUST_B_ID=""
PRODUCT_A_ID=""
PRODUCT_B_ID=""
PURCHASE_A_ID=""
PURCHASE_B_ID=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

create_stocked_product() {
  local name="$1" desc="$2" stock="$3" body pid
  body="$(jq -n --arg name "$name" --arg description "$desc" '{name: $name, description: $description}')"
  cv_http POST /products "$body" -H "Authorization: Bearer $ADMIN_TOKEN"
  [ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  pid="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
  [ -n "$pid" ] || cv_fail "product creation returned no id" $LINENO

  body="$(jq -n --argjson quantity "$stock" '{quantity: $quantity}')"
  cv_http POST "/inventory/${pid}/restock" "$body" -H "Authorization: Bearer $ADMIN_TOKEN"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  CREATED_PRODUCT_ID="$pid"
}

# Given
cv_step Given "create purchases for customer A and customer B" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create and stock products for customer A and customer B" $LINENO
create_stocked_product "Customer A Item ${CASE_SUFFIX}" "Item bought by customer A ${CASE_SUFFIX}" 10
PRODUCT_A_ID="$CREATED_PRODUCT_ID"
create_stocked_product "Customer B Secret Item ${CASE_SUFFIX}" "Item bought by customer B ${CASE_SUFFIX}" 10
PRODUCT_B_ID="$CREATED_PRODUCT_ID"

cv_prereq "register customer A and record a purchase" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Customer A ${CASE_SUFFIX}" --arg email "custa-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer A registration failed: HTTP $CV_HTTP_STATUS" $LINENO
CUST_A_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_A_TOKEN" ] && [ -n "$CUST_A_ID" ] || cv_fail "customer A missing token or id" $LINENO

cv_http POST /purchases "$(jq -n --arg pid "$PRODUCT_A_ID" '{productId: $pid, quantity: 2}')" -H "Authorization: Bearer $CUST_A_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer A purchase failed: HTTP $CV_HTTP_STATUS" $LINENO
PURCHASE_A_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"

cv_prereq "register customer B and record a purchase" $LINENO
cv_http POST /auth/register "$(jq -n --arg name "Customer B ${CASE_SUFFIX}" --arg email "custb-${CASE_SUFFIX}@example.com" --arg password "Password123!" '{name: $name, email: $email, password: $password}')"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer B registration failed: HTTP $CV_HTTP_STATUS" $LINENO
CUST_B_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_B_TOKEN" ] && [ -n "$CUST_B_ID" ] || cv_fail "customer B missing token or id" $LINENO

cv_http POST /purchases "$(jq -n --arg pid "$PRODUCT_B_ID" '{productId: $pid, quantity: 3}')" -H "Authorization: Bearer $CUST_B_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer B purchase failed: HTTP $CV_HTTP_STATUS" $LINENO
PURCHASE_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"

# When
cv_step When "customer A requests their purchase history including with customer B's userId parameter" $LINENO
cv_http GET /purchases/me -H "Authorization: Bearer $CUST_A_TOKEN"
HIST_STATUS="$CV_HTTP_STATUS"
HIST_BODY="$CV_HTTP_BODY"

cv_http GET "/purchases/me?userId=${CUST_B_ID}" -H "Authorization: Bearer $CUST_A_TOKEN"
SPOOF_STATUS="$CV_HTTP_STATUS"
SPOOF_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify only customer A's purchases are returned and none of customer B's" $LINENO
[ "$HIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases/me got $HIST_STATUS: $HIST_BODY" $LINENO

hist_len="$(printf '%s' "$HIST_BODY" | jq 'length')"
[ "$hist_len" = "1" ] || cv_fail "expected 1 purchase in customer A history got $hist_len: $HIST_BODY" $LINENO

has_a="$(printf '%s' "$HIST_BODY" | jq --arg id "$PURCHASE_A_ID" --arg uid "$CUST_A_ID" '[.[] | select(.id == $id and .userId == $uid)] | length')"
[ "$has_a" = "1" ] || cv_fail "expected customer A's own purchase ($PURCHASE_A_ID) in history: $HIST_BODY" $LINENO

has_foreign="$(printf '%s' "$HIST_BODY" | jq --arg bid "$PURCHASE_B_ID" --arg buid "$CUST_B_ID" --arg bpid "$PRODUCT_B_ID" --arg auid "$CUST_A_ID" '[.[] | select(.id == $bid or .userId == $buid or .productId == $bpid or .userId != $auid)] | length')"
[ "$has_foreign" = "0" ] || cv_fail "customer A history exposed customer B's purchase data: $HIST_BODY" $LINENO

if [ "$SPOOF_STATUS" = "200" ]; then
  spoof_foreign="$(printf '%s' "$SPOOF_BODY" | jq --arg bid "$PURCHASE_B_ID" --arg buid "$CUST_B_ID" --arg bpid "$PRODUCT_B_ID" --arg auid "$CUST_A_ID" '[.[] | select(.id == $bid or .userId == $buid or .productId == $bpid or .userId != $auid)] | length')"
  [ "$spoof_foreign" = "0" ] || cv_fail "GET /purchases/me?userId=${CUST_B_ID} exposed customer B's purchase data: $SPOOF_BODY" $LINENO
elif [ "$SPOOF_STATUS" -lt 400 ] || [ "$SPOOF_STATUS" -ge 500 ]; then
  cv_fail "unexpected status $SPOOF_STATUS from GET /purchases/me?userId=${CUST_B_ID}: $SPOOF_BODY" $LINENO
fi

# Cleanup
cv_step Cleanup "remove created products and cascaded purchase records" $LINENO
if [ -n "$PRODUCT_A_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_A_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi
if [ -n "$PRODUCT_B_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_B_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_10"
