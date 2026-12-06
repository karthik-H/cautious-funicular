#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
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
REG_BODY="$(jq -n --arg name "Customer Twelve ${CASE_SUFFIX}" --arg email "cust12-${CASE_SUFFIX}@example.com" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
CUST_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$CUST_ID" ] || cv_fail "customer registration returned no user.id" $LINENO
[ -n "$CUST_TOKEN" ] || cv_fail "customer registration returned no token" $LINENO

# When
cv_step When "admin tries to set the user's role to an invalid value neither customer nor admin" $LINENO
cv_http PATCH "/users/${CUST_ID}/role" '{"role":"SUPERADMIN"}' -H "Authorization: Bearer $ADMIN_TOKEN"
BAD_ROLE_STATUS="$CV_HTTP_STATUS"
BAD_ROLE_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify invalid role change is refused and the user's role remains unchanged" $LINENO
[ "$BAD_ROLE_STATUS" = "400" ] || cv_fail "expected HTTP 400 for invalid role value got $BAD_ROLE_STATUS: $BAD_ROLE_BODY" $LINENO

cv_http GET /users/me -H "Authorization: Bearer $CUST_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me got $CV_HTTP_STATUS" $LINENO
me_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role // empty')"
[ "$me_role" = "CUSTOMER" ] || cv_fail "expected role to remain 'CUSTOMER' in GET /users/me got '$me_role'" $LINENO

cv_http GET /users -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users got $CV_HTTP_STATUS" $LINENO
stored_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg id "$CUST_ID" '.[] | select(.id == $id) | .role')"
[ "$stored_role" = "CUSTOMER" ] || cv_fail "expected stored role to remain 'CUSTOMER' in GET /users got '$stored_role'" $LINENO

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; customer role remained unchanged" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_12"
