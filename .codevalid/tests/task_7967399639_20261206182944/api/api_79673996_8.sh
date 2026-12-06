#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
USER1_EMAIL="user8a-${CASE_SUFFIX}@example.com"
USER1_ID=""
USER2_EMAIL="user8b-${CASE_SUFFIX}@example.com"
USER2_ID=""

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

cv_prereq "register first customer account" $LINENO
BODY1="$(jq -n --arg name "User Eight A ${CASE_SUFFIX}" --arg email "$USER1_EMAIL" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$BODY1"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "first registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER1_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$USER1_ID" ] || cv_fail "first registration returned no user.id" $LINENO

cv_prereq "register second customer account" $LINENO
BODY2="$(jq -n --arg name "User Eight B ${CASE_SUFFIX}" --arg email "$USER2_EMAIL" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$BODY2"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "second registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
USER2_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$USER2_ID" ] || cv_fail "second registration returned no user.id" $LINENO

# When
cv_step When "logged-in admin requests the list of all users" $LINENO
cv_http GET /users -H "Authorization: Bearer $ADMIN_TOKEN"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify every registered account is returned with its email and single role" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users got $LIST_STATUS: $LIST_BODY" $LINENO

printf '%s' "$LIST_BODY" | jq -e 'type == "array"' >/dev/null 2>&1 \
  || cv_fail "expected JSON array from GET /users got: $LIST_BODY" $LINENO

printf '%s' "$LIST_BODY" | jq -e 'all(.[]; (.email | type == "string" and length > 0) and (.role | type == "string" and (. == "CUSTOMER" or . == "ADMIN")) and (has("roles") | not))' >/dev/null 2>&1 \
  || cv_fail "expected every user entry to have non-empty email and single valid role, got: $LIST_BODY" $LINENO

admin_found="$(printf '%s' "$LIST_BODY" | jq -r --arg email "$SEED_ADMIN_EMAIL" '[.[] | select(.email == $email and .role == "ADMIN")] | length')"
[ "$admin_found" = "1" ] || cv_fail "expected seeded admin '$SEED_ADMIN_EMAIL' with role ADMIN in user list, got count $admin_found" $LINENO

u1_found="$(printf '%s' "$LIST_BODY" | jq -r --arg id "$USER1_ID" --arg email "$USER1_EMAIL" '[.[] | select(.id == $id and .email == $email and .role == "CUSTOMER")] | length')"
[ "$u1_found" = "1" ] || cv_fail "expected user1 '$USER1_EMAIL' with role CUSTOMER in user list, got count $u1_found" $LINENO

u2_found="$(printf '%s' "$LIST_BODY" | jq -r --arg id "$USER2_ID" --arg email "$USER2_EMAIL" '[.[] | select(.id == $id and .email == $email and .role == "CUSTOMER")] | length')"
[ "$u2_found" = "1" ] || cv_fail "expected user2 '$USER2_EMAIL' with role CUSTOMER in user list, got count $u2_found" $LINENO

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; registered test users have unique emails" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_8"
