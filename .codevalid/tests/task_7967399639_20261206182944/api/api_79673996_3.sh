#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
VICTIM_EMAIL="victim3-${CASE_SUFFIX}@example.com"
VICTIM_ID=""

ATTACKER_NAME="Role Escalator ${CASE_SUFFIX}"
ATTACKER_EMAIL="attacker3-${CASE_SUFFIX}@example.com"
ATTACKER_PASSWORD="Password123!"

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "sign in as seeded admin and register a target customer account" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "register target customer account" $LINENO
VICTIM_BODY="$(jq -n --arg name "Victim Three ${CASE_SUFFIX}" --arg email "$VICTIM_EMAIL" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$VICTIM_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "victim registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
VICTIM_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$VICTIM_ID" ] || cv_fail "victim registration returned no user.id" $LINENO

# When
cv_step When "anonymous person registers while requesting role ADMIN in payload" $LINENO
ATTACKER_BODY="$(jq -n --arg name "$ATTACKER_NAME" --arg email "$ATTACKER_EMAIL" --arg password "$ATTACKER_PASSWORD" \
  '{name: $name, email: $email, password: $password, role: "ADMIN"}')"
cv_http POST /auth/register "$ATTACKER_BODY"
REG_STATUS="$CV_HTTP_STATUS"
REG_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify account gets customer role only and cannot list users or promote anyone" $LINENO
[ "$REG_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /auth/register got $REG_STATUS: $REG_RESP" $LINENO

ATTACKER_ID="$(printf '%s' "$REG_RESP" | jq -r '.user.id // empty')"
ATTACKER_TOKEN="$(printf '%s' "$REG_RESP" | jq -r '.token // empty')"
ATTACKER_ROLE="$(printf '%s' "$REG_RESP" | jq -r '.user.role // empty')"
[ -n "$ATTACKER_ID" ] || cv_fail "expected attacker user.id in register response" $LINENO
[ -n "$ATTACKER_TOKEN" ] || cv_fail "expected attacker token in register response" $LINENO
[ "$ATTACKER_ROLE" = "CUSTOMER" ] || cv_fail "security violation: registrant received role '$ATTACKER_ROLE' instead of CUSTOMER" $LINENO

cv_http GET /users/me -H "Authorization: Bearer $ATTACKER_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me got $CV_HTTP_STATUS" $LINENO
me_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role // empty')"
[ "$me_role" = "CUSTOMER" ] || cv_fail "security violation: GET /users/me returned role '$me_role' instead of CUSTOMER" $LINENO

cv_http GET /users -H "Authorization: Bearer $ATTACKER_TOKEN"
case "$CV_HTTP_STATUS" in
  2*) cv_fail "security violation: self-registered user was allowed to list users (HTTP $CV_HTTP_STATUS): $CV_HTTP_BODY" $LINENO ;;
esac
if printf '%s' "$CV_HTTP_BODY" | grep -Fq "$VICTIM_EMAIL"; then
  cv_fail "security violation: GET /users leaked victim email '$VICTIM_EMAIL' to registrant" $LINENO
fi

cv_http PATCH "/users/${VICTIM_ID}/role" '{"role":"ADMIN"}' -H "Authorization: Bearer $ATTACKER_TOKEN"
case "$CV_HTTP_STATUS" in
  2*) cv_fail "security violation: self-registered user promoted victim (HTTP $CV_HTTP_STATUS): $CV_HTTP_BODY" $LINENO ;;
esac

cv_http PATCH "/users/${ATTACKER_ID}/role" '{"role":"ADMIN"}' -H "Authorization: Bearer $ATTACKER_TOKEN"
case "$CV_HTTP_STATUS" in
  2*) cv_fail "security violation: self-registered user promoted self (HTTP $CV_HTTP_STATUS): $CV_HTTP_BODY" $LINENO ;;
esac

cv_http GET /users -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from admin GET /users got $CV_HTTP_STATUS" $LINENO

stored_attacker_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg id "$ATTACKER_ID" '.[] | select(.id == $id) | .role')"
stored_victim_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg id "$VICTIM_ID" '.[] | select(.id == $id) | .role')"
[ "$stored_attacker_role" = "CUSTOMER" ] || cv_fail "security violation: attacker stored role is '$stored_attacker_role', expected CUSTOMER" $LINENO
[ "$stored_victim_role" = "CUSTOMER" ] || cv_fail "security violation: victim stored role changed to '$stored_victim_role', expected CUSTOMER" $LINENO

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; both test accounts remain customers with unique emails" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_3"
