#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

CUST_EMAIL="cust14-${CASE_SUFFIX}@example.com"
CUST_ID=""
CUST_TOKEN=""
SEED_ADMIN_TOKEN=""

# Given
cv_step Given "register a fresh customer account to be promoted by the seeded admin" $LINENO
cv_prereq "register customer account" $LINENO
REG_BODY="$(jq -n --arg name "Seed Target ${CASE_SUFFIX}" --arg email "$CUST_EMAIL" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
CUST_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$CUST_ID" ] || cv_fail "customer registration returned no user.id" $LINENO
[ -n "$CUST_TOKEN" ] || cv_fail "customer registration returned no token" $LINENO

# When
cv_step When "seeded admin logs in, lists all users, and promotes the customer to admin" $LINENO
LOGIN_BODY="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_BODY"
LOGIN_STATUS="$CV_HTTP_STATUS"
LOGIN_RESP="$CV_HTTP_BODY"
SEED_ADMIN_TOKEN="$(printf '%s' "$LOGIN_RESP" | jq -r '.token // empty' 2>/dev/null || true)"

LIST_STATUS=""
LIST_BODY=""
PROMOTE_STATUS=""
PROMOTE_BODY=""
if [ -n "$SEED_ADMIN_TOKEN" ]; then
  cv_http GET /users -H "Authorization: Bearer $SEED_ADMIN_TOKEN"
  LIST_STATUS="$CV_HTTP_STATUS"
  LIST_BODY="$CV_HTTP_BODY"

  cv_http PATCH "/users/${CUST_ID}/role" '{"role":"ADMIN"}' -H "Authorization: Bearer $SEED_ADMIN_TOKEN"
  PROMOTE_STATUS="$CV_HTTP_STATUS"
  PROMOTE_BODY="$CV_HTTP_BODY"
fi

# Then
cv_step Then "verify seeded admin logged in, listed all users, and promoted the customer to admin" $LINENO
[ "$LOGIN_STATUS" = "200" ] || cv_fail "expected HTTP 200 for seeded admin login got $LOGIN_STATUS: $LOGIN_RESP" $LINENO
[ -n "$SEED_ADMIN_TOKEN" ] || cv_fail "expected token from seeded admin login got: $LOGIN_RESP" $LINENO

admin_email="$(printf '%s' "$LOGIN_RESP" | jq -r '.user.email // empty')"
admin_role="$(printf '%s' "$LOGIN_RESP" | jq -r '.user.role // empty')"
[ "$admin_email" = "$SEED_ADMIN_EMAIL" ] || cv_fail "expected seeded admin email '$SEED_ADMIN_EMAIL' got '$admin_email'" $LINENO
[ "$admin_role" = "ADMIN" ] || cv_fail "expected seeded admin role 'ADMIN' got '$admin_role'" $LINENO

[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users by seeded admin got $LIST_STATUS: $LIST_BODY" $LINENO
admin_in_list="$(printf '%s' "$LIST_BODY" | jq -r --arg email "$SEED_ADMIN_EMAIL" '[.[] | select(.email == $email and .role == "ADMIN")] | length')"
cust_in_list="$(printf '%s' "$LIST_BODY" | jq -r --arg id "$CUST_ID" '[.[] | select(.id == $id)] | length')"
[ "$admin_in_list" = "1" ] || cv_fail "expected seeded admin in GET /users list, got count $admin_in_list" $LINENO
[ "$cust_in_list" = "1" ] || cv_fail "expected registered customer in GET /users list, got count $cust_in_list" $LINENO

[ "$PROMOTE_STATUS" = "200" ] || cv_fail "expected HTTP 200 from PATCH /users/${CUST_ID}/role by seeded admin got $PROMOTE_STATUS: $PROMOTE_BODY" $LINENO
promoted_role="$(printf '%s' "$PROMOTE_BODY" | jq -r '.role // empty')"
[ "$promoted_role" = "ADMIN" ] || cv_fail "expected promoted user role 'ADMIN' got '$promoted_role'" $LINENO

cv_http GET /users/me -H "Authorization: Bearer $CUST_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me got $CV_HTTP_STATUS" $LINENO
stored_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role // empty')"
[ "$stored_role" = "ADMIN" ] || cv_fail "expected stored role 'ADMIN' after seeded admin promotion got '$stored_role'" $LINENO

# Cleanup
cv_step Cleanup "demote promoted test user back to customer" $LINENO
if [ -n "$CUST_ID" ] && [ -n "$SEED_ADMIN_TOKEN" ]; then
  cv_http PATCH "/users/${CUST_ID}/role" '{"role":"CUSTOMER"}' -H "Authorization: Bearer $SEED_ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_14"
