#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
ORIG_NAME="Original User ${CASE_SUFFIX}"
ORIG_EMAIL="dup-${CASE_SUFFIX}@example.com"
ORIG_PASSWORD="OriginalPass123!"
ORIG_ID=""

DUP_NAME="Duplicate User ${CASE_SUFFIX}"
DUP_PASSWORD="DifferentPass456!"

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "authenticate seeded admin and register an existing user account" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "register original user account" $LINENO
ORIG_BODY="$(jq -n --arg name "$ORIG_NAME" --arg email "$ORIG_EMAIL" --arg password "$ORIG_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$ORIG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "initial registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ORIG_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$ORIG_ID" ] || cv_fail "initial registration returned no user.id" $LINENO

# When
cv_step When "attempt to register a second account with the already used email" $LINENO
DUP_BODY="$(jq -n --arg name "$DUP_NAME" --arg email "$ORIG_EMAIL" --arg password "$DUP_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$DUP_BODY"
DUP_STATUS="$CV_HTTP_STATUS"
DUP_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify duplicate registration is refused, no second account exists, and original is unchanged" $LINENO
[ "$DUP_STATUS" = "409" ] || cv_fail "expected HTTP 409 for duplicate email registration got $DUP_STATUS: $DUP_RESP" $LINENO

dup_token="$(printf '%s' "$DUP_RESP" | jq -r '.token // empty' 2>/dev/null || true)"
[ -z "$dup_token" ] || cv_fail "expected no token on refused duplicate registration, got: $DUP_RESP" $LINENO

cv_http GET /users -H "Authorization: Bearer $ADMIN_TOKEN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

match_count="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg email "$ORIG_EMAIL" '[.[] | select(.email == $email)] | length')"
[ "$match_count" = "1" ] || cv_fail "expected exactly 1 account for email '$ORIG_EMAIL' got $match_count" $LINENO

stored_id="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg email "$ORIG_EMAIL" '.[] | select(.email == $email) | .id')"
stored_name="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg email "$ORIG_EMAIL" '.[] | select(.email == $email) | .name')"
stored_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r --arg email "$ORIG_EMAIL" '.[] | select(.email == $email) | .role')"

[ "$stored_id" = "$ORIG_ID" ] || cv_fail "expected existing account id '$ORIG_ID' unchanged, got '$stored_id'" $LINENO
[ "$stored_name" = "$ORIG_NAME" ] || cv_fail "expected existing account name '$ORIG_NAME' unchanged, got '$stored_name'" $LINENO
[ "$stored_role" = "CUSTOMER" ] || cv_fail "expected existing account role 'CUSTOMER' unchanged, got '$stored_role'" $LINENO

ORIG_LOGIN="$(jq -n --arg email "$ORIG_EMAIL" --arg password "$ORIG_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$ORIG_LOGIN"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected original credentials to still log in, got HTTP $CV_HTTP_STATUS" $LINENO

DUP_LOGIN="$(jq -n --arg email "$ORIG_EMAIL" --arg password "$DUP_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$DUP_LOGIN"
[ "$CV_HTTP_STATUS" = "401" ] || cv_fail "expected duplicate attempt password not to overwrite original password, got HTTP $CV_HTTP_STATUS" $LINENO

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; original user has unique test email" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_2"
