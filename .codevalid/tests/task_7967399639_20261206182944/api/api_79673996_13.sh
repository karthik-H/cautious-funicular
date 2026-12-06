#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUST_EMAIL="cust13-${CASE_SUFFIX}@example.com"
CUST_PASSWORD="Password123!"
CUST_ID=""
OLD_TOKEN=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "sign in as seeded admin, register and log in as a customer, and keep that pre-promotion token" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "register customer account" $LINENO
REG_BODY="$(jq -n --arg name "Customer Thirteen ${CASE_SUFFIX}" --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_ID" ] || cv_fail "customer registration returned no user.id" $LINENO

cv_prereq "log in as customer and retain the pre-promotion token" $LINENO
LOGIN_BODY="$(jq -n --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_BODY"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "customer login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
OLD_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$OLD_TOKEN" ] || cv_fail "customer login returned no token" $LINENO

cv_prereq "confirm pre-promotion token cannot list users yet" $LINENO
cv_http GET /users -H "Authorization: Bearer $OLD_TOKEN"
[ "$CV_HTTP_STATUS" = "403" ] || cv_fail "expected HTTP 403 before promotion got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

# When
cv_step When "admin promotes the customer to admin and the user immediately lists users using the older token" $LINENO
cv_http PATCH "/users/${CUST_ID}/role" '{"role":"ADMIN"}' -H "Authorization: Bearer $ADMIN_TOKEN"
PROMOTE_STATUS="$CV_HTTP_STATUS"
PROMOTE_BODY="$CV_HTTP_BODY"

cv_http GET /users -H "Authorization: Bearer $OLD_TOKEN"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify promotion took effect immediately on the older token and user can list all users" $LINENO
[ "$PROMOTE_STATUS" = "200" ] || cv_fail "expected HTTP 200 from PATCH /users/${CUST_ID}/role got $PROMOTE_STATUS: $PROMOTE_BODY" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users using pre-promotion token got $LIST_STATUS: $LIST_BODY" $LINENO

printf '%s' "$LIST_BODY" | jq -e 'type == "array"' >/dev/null 2>&1 \
  || cv_fail "expected JSON array from GET /users got: $LIST_BODY" $LINENO

self_entry="$(printf '%s' "$LIST_BODY" | jq -r --arg id "$CUST_ID" '[.[] | select(.id == $id and .role == "ADMIN")] | length')"
[ "$self_entry" = "1" ] || cv_fail "expected promoted user '$CUST_ID' with role ADMIN in list, got count $self_entry" $LINENO

admin_entry="$(printf '%s' "$LIST_BODY" | jq -r --arg email "$SEED_ADMIN_EMAIL" '[.[] | select(.email == $email and .role == "ADMIN")] | length')"
[ "$admin_entry" = "1" ] || cv_fail "expected seeded admin in list returned to newly promoted user, got count $admin_entry" $LINENO

cv_http GET /users/me -H "Authorization: Bearer $OLD_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me with older token got $CV_HTTP_STATUS" $LINENO
me_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role // empty')"
[ "$me_role" = "ADMIN" ] || cv_fail "expected role 'ADMIN' in GET /users/me with older token got '$me_role'" $LINENO

# Cleanup
cv_step Cleanup "demote promoted test user back to customer" $LINENO
if [ -n "$CUST_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http PATCH "/users/${CUST_ID}/role" '{"role":"CUSTOMER"}' -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_13"
