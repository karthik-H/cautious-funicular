#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
ID_A=""
TOKEN_A=""
ID_B=""
TOKEN_B=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "sign in as seeded admin and register two customer accounts" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "register customer A" $LINENO
BODY_A="$(jq -n --arg name "Customer 11A ${CASE_SUFFIX}" --arg email "cust11a-${CASE_SUFFIX}@example.com" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$BODY_A"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer A registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ID_A="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
TOKEN_A="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ID_A" ] || cv_fail "customer A registration returned no user.id" $LINENO
[ -n "$TOKEN_A" ] || cv_fail "customer A registration returned no token" $LINENO

cv_prereq "register customer B" $LINENO
BODY_B="$(jq -n --arg name "Customer 11B ${CASE_SUFFIX}" --arg email "cust11b-${CASE_SUFFIX}@example.com" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$BODY_B"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer B registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ID_B="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
TOKEN_B="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ID_B" ] || cv_fail "customer B registration returned no user.id" $LINENO
[ -n "$TOKEN_B" ] || cv_fail "customer B registration returned no token" $LINENO

# When
cv_step When "logged-in customer tries to promote themselves and then another customer to admin" $LINENO
cv_http PATCH "/users/${ID_A}/role" '{"role":"ADMIN"}' -H "Authorization: Bearer $TOKEN_A"
SELF_STATUS="$CV_HTTP_STATUS"
SELF_BODY="$CV_HTTP_BODY"

cv_http PATCH "/users/${ID_B}/role" '{"role":"ADMIN"}' -H "Authorization: Bearer $TOKEN_A"
OTHER_STATUS="$CV_HTTP_STATUS"
OTHER_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify both promotion attempts are refused and both users remain customers" $LINENO
case "$SELF_STATUS" in
  2*) cv_fail "security violation: customer promoted themselves to admin (HTTP $SELF_STATUS): $SELF_BODY" $LINENO ;;
esac
case "$OTHER_STATUS" in
  2*) cv_fail "security violation: customer promoted another user to admin (HTTP $OTHER_STATUS): $OTHER_BODY" $LINENO ;;
esac

cv_http GET /users/me -H "Authorization: Bearer $TOKEN_A"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me for customer A got $CV_HTTP_STATUS" $LINENO
role_a="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role // empty')"
[ "$role_a" = "CUSTOMER" ] || cv_fail "security violation: customer A role changed to '$role_a', expected CUSTOMER" $LINENO

cv_http GET /users/me -H "Authorization: Bearer $TOKEN_B"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me for customer B got $CV_HTTP_STATUS" $LINENO
role_b="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role // empty')"
[ "$role_b" = "CUSTOMER" ] || cv_fail "security violation: customer B role changed to '$role_b', expected CUSTOMER" $LINENO

cv_http GET /users -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin GET /users got $CV_HTTP_STATUS" $LINENO
stored_a="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg id "$ID_A" '.[] | select(.id == $id) | .role')"
stored_b="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg id "$ID_B" '.[] | select(.id == $id) | .role')"
[ "$stored_a" = "CUSTOMER" ] || cv_fail "security violation: stored role for customer A is '$stored_a', expected CUSTOMER" $LINENO
[ "$stored_b" = "CUSTOMER" ] || cv_fail "security violation: stored role for customer B is '$stored_b', expected CUSTOMER" $LINENO

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; both test users remain customers with unique emails" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_11"
