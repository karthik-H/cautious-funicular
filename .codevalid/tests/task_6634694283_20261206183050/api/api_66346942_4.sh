#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUST1_TOKEN=""
CUST1_ID=""
CUST2_TOKEN=""
CUST2_ID=""
PRODUCT_ID=""
WORK_DIR="$(mktemp -d)"

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

register_customer() {
  local name="$1" email="$2" password="$3" body
  body="$(jq -n --arg name "$name" --arg email "$email" --arg password "$password" '{name: $name, email: $email, password: $password}')"
  cv_http POST /auth/register "$body"
  [ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
}

# Given
cv_step Given "create a product with stock for only one buyer and register two customers" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "create product and restock to 3 units" $LINENO
CREATE_BODY="$(jq -n --arg name "Race Item ${CASE_SUFFIX}" --arg description "Concurrent purchase test ${CASE_SUFFIX}" '{name: $name, description: $description}')"
cv_http POST /products "$CREATE_BODY" -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "product creation failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
PRODUCT_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
[ -n "$PRODUCT_ID" ] || cv_fail "product creation returned no id" $LINENO

cv_http POST "/inventory/${PRODUCT_ID}/restock" '{"quantity":3}' -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "restock failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "register first customer" $LINENO
register_customer "Racer One ${CASE_SUFFIX}" "racer1-${CASE_SUFFIX}@example.com" "Password123!"
CUST1_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST1_TOKEN" ] && [ -n "$CUST1_ID" ] || cv_fail "first customer missing token or id" $LINENO

cv_prereq "register second customer" $LINENO
register_customer "Racer Two ${CASE_SUFFIX}" "racer2-${CASE_SUFFIX}@example.com" "Password123!"
CUST2_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
CUST2_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST2_TOKEN" ] && [ -n "$CUST2_ID" ] || cv_fail "second customer missing token or id" $LINENO

# When
cv_step When "two customers simultaneously request 3 units each from the 3-unit stock" $LINENO
BUY_BODY="$(jq -n --arg productId "$PRODUCT_ID" --argjson quantity 3 '{productId: $productId, quantity: $quantity}')"

mkdir -p "$WORK_DIR/r1" "$WORK_DIR/r2"

(
  export TMPDIR="$WORK_DIR/r1"
  cv_http POST /purchases "$BUY_BODY" -H "Authorization: Bearer $CUST1_TOKEN" >"$WORK_DIR/out1"
  printf '%s' "$CV_HTTP_STATUS" >"$WORK_DIR/status1"
  printf '%s' "$CV_HTTP_BODY" >"$WORK_DIR/body1"
) &
PID1=$!

(
  export TMPDIR="$WORK_DIR/r2"
  cv_http POST /purchases "$BUY_BODY" -H "Authorization: Bearer $CUST2_TOKEN" >"$WORK_DIR/out2"
  printf '%s' "$CV_HTTP_STATUS" >"$WORK_DIR/status2"
  printf '%s' "$CV_HTTP_BODY" >"$WORK_DIR/body2"
) &
PID2=$!

wait "$PID1"
wait "$PID2"

cat "$WORK_DIR/out1"
cat "$WORK_DIR/out2"

STATUS1="$(cat "$WORK_DIR/status1")"
BODY1="$(cat "$WORK_DIR/body1")"
STATUS2="$(cat "$WORK_DIR/status2")"
BODY2="$(cat "$WORK_DIR/body2")"

# Then
cv_step Then "verify exactly one purchase succeeded, one was rejected as insufficient stock, and stock is zero" $LINENO
WIN_COUNT=0
CONFLICT_COUNT=0
WINNER_ID=""
CONFLICT_BODY=""

if [ "$STATUS1" = "201" ]; then
  WIN_COUNT=$((WIN_COUNT + 1))
  WINNER_ID="$CUST1_ID"
elif [ "$STATUS1" = "409" ]; then
  CONFLICT_COUNT=$((CONFLICT_COUNT + 1))
  CONFLICT_BODY="$BODY1"
else
  cv_fail "unexpected HTTP status $STATUS1 for customer 1: $BODY1" $LINENO
fi

if [ "$STATUS2" = "201" ]; then
  WIN_COUNT=$((WIN_COUNT + 1))
  WINNER_ID="$CUST2_ID"
elif [ "$STATUS2" = "409" ]; then
  CONFLICT_COUNT=$((CONFLICT_COUNT + 1))
  CONFLICT_BODY="$BODY2"
else
  cv_fail "unexpected HTTP status $STATUS2 for customer 2: $BODY2" $LINENO
fi

[ "$WIN_COUNT" = "1" ] || cv_fail "expected exactly 1 purchase to succeed got $WIN_COUNT (statuses: $STATUS1, $STATUS2)" $LINENO
[ "$CONFLICT_COUNT" = "1" ] || cv_fail "expected exactly 1 purchase to fail with 409 got $CONFLICT_COUNT (statuses: $STATUS1, $STATUS2)" $LINENO

err_code="$(printf '%s' "$CONFLICT_BODY" | jq -r '.error.code // empty')"
[ "$err_code" = "INSUFFICIENT_STOCK" ] || cv_fail "expected rejected purchase error.code 'INSUFFICIENT_STOCK' got '$err_code' (body: $CONFLICT_BODY)" $LINENO

cv_http GET "/products/${PRODUCT_ID}"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products/${PRODUCT_ID} got $CV_HTTP_STATUS" $LINENO
stock_after="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.quantityAvailable')"
[ "$stock_after" = "0" ] || cv_fail "expected stock to be 0 (never negative) got '$stock_after'" $LINENO

cv_http GET /purchases -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /purchases got $CV_HTTP_STATUS" $LINENO
prod_purchases="$(printf '%s' "$CV_HTTP_BODY" | jq --arg pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)] | length')"
[ "$prod_purchases" = "1" ] || cv_fail "expected exactly 1 purchase record for product $PRODUCT_ID got $prod_purchases" $LINENO
recorded_winner="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg pid "$PRODUCT_ID" '[.[] | select(.productId == $pid)][0].userId // empty')"
[ "$recorded_winner" = "$WINNER_ID" ] || cv_fail "expected recorded purchase userId '$WINNER_ID' got '$recorded_winner'" $LINENO

# Cleanup
cv_step Cleanup "remove created product and temporary files" $LINENO
rm -rf "$WORK_DIR"
if [ -n "$PRODUCT_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http DELETE "/products/${PRODUCT_ID}" -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_66346942_4"
