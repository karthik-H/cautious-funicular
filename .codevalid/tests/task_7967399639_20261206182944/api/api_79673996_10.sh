#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUST_EMAIL="cust10-${CASE_SUFFIX}@example.com"
CUST_ID=""
CUST_TOKEN=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "sign in as seeded admin and register a customer account" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "register customer account" $LINENO
REG_BODY="$(jq -n --arg name "Promote Target ${CASE_SUFFIX}" --arg email "$CUST_EMAIL" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
CUST_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
init_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.role // empty')"
[ -n "$CUST_ID" ] || cv_fail "customer registration returned no user.id" $LINENO
[ -n "$CUST_TOKEN" ] || cv_fail "customer registration returned no token" $LINENO
[ "$init_role" = "CUSTOMER" ] || cv_fail "expected initial role CUSTOMER got '$init_role'" $LINENO

# When
cv_step When "logged-in admin promotes the customer to the admin role" $LINENO
cv_http PATCH "/users/${CUST_ID}/role" '{"role":"ADMIN"}' -H "Authorization: Bearer $ADMIN_TOKEN"
PROMOTE_STATUS="$CV_HTTP_STATUS"
PROMOTE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify stored role becomes admin and user still holds exactly one role" $LINENO
[ "$PROMOTE_STATUS" = "200" ] || cv_fail "expected HTTP 200 from PATCH /users/${CUST_ID}/role got $PROMOTE_STATUS: $PROMOTE_BODY" $LINENO

resp_id="$(printf '%s' "$PROMOTE_BODY" | jq -r '.id // empty')"
resp_role="$(printf '%s' "$PROMOTE_BODY" | jq -r '.role // empty')"
resp_role_type="$(printf '%s' "$PROMOTE_BODY" | jq -r '.role | type')"
resp_has_roles="$(printf '%s' "$PROMOTE_BODY" | jq -r 'has("roles")')"

[ "$resp_id" = "$CUST_ID" ] || cv_fail "expected response id '$CUST_ID' got '$resp_id'" $LINENO
[ "$resp_role_type" = "string" ] || cv_fail "expected single string role, got type '$resp_role_type'" $LINENO
[ "$resp_role" = "ADMIN" ] || cv_fail "expected promoted role 'ADMIN' got '$resp_role'" $LINENO
[ "$resp_has_roles" = "false" ] || cv_fail "expected single role field without roles array, got: $PROMOTE_BODY" $LINENO

cv_http GET /users/me -H "Authorization: Bearer $CUST_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me got $CV_HTTP_STATUS" $LINENO
me_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role // empty')"
me_role_type="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role | type')"
[ "$me_role_type" = "string" ] || cv_fail "expected single string role in GET /users/me, got type '$me_role_type'" $LINENO
[ "$me_role" = "ADMIN" ] || cv_fail "expected stored role 'ADMIN' in GET /users/me got '$me_role'" $LINENO

cv_http GET /users -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users got $CV_HTTP_STATUS" $LINENO
list_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg id "$CUST_ID" '.[] | select(.id == $id) | .role')"
[ "$list_role" = "ADMIN" ] || cv_fail "expected stored role 'ADMIN' in GET /users got '$list_role'" $LINENO

# Cleanup
cv_step Cleanup "demote promoted test user back to customer" $LINENO
if [ -n "$CUST_ID" ] && [ -n "$ADMIN_TOKEN" ]; then
  cv_http PATCH "/users/${CUST_ID}/role" '{"role":"CUSTOMER"}' -H "Authorization: Bearer $ADMIN_TOKEN"
fi

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_10"
