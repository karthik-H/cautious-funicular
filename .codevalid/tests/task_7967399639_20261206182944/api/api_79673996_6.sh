#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
CUST_EMAIL="cust6-${CASE_SUFFIX}@example.com"
CUST_PASSWORD="SecretPass6-${CASE_SUFFIX}!"
CUST_TOKEN=""

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

assert_no_password_exposure() {
  local label="$1" body="$2"
  if printf '%s' "$body" | jq -e '[.. | objects | keys[]] | any(. == "password" or . == "passwordHash" or . == "password_hash")' >/dev/null 2>&1; then
    cv_fail "security violation: $label exposed password/passwordHash field: $body" $LINENO
  fi
  if printf '%s' "$body" | grep -Eq '\$2[aby]\$[0-9]{2}\$'; then
    cv_fail "security violation: $label exposed a bcrypt password hash" $LINENO
  fi
  if printf '%s' "$body" | grep -Fq "$CUST_PASSWORD"; then
    cv_fail "security violation: $label exposed plaintext customer password" $LINENO
  fi
  if printf '%s' "$body" | grep -Fq "$SEED_ADMIN_PASSWORD"; then
    cv_fail "security violation: $label exposed plaintext admin password" $LINENO
  fi
}

# Given
cv_step Given "sign in as seeded admin and register and log in as a customer" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

cv_prereq "register and log in customer account" $LINENO
REG_BODY="$(jq -n --arg name "Customer Six ${CASE_SUFFIX}" --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

LOGIN_BODY="$(jq -n --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_BODY"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "customer login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$CUST_TOKEN" ] || cv_fail "customer login returned no token" $LINENO

# When
cv_step When "customer requests own account details and admin requests the list of all users" $LINENO
cv_http GET /users/me -H "Authorization: Bearer $CUST_TOKEN"
ME_STATUS="$CV_HTTP_STATUS"
ME_BODY="$CV_HTTP_BODY"

cv_http GET /users -H "Authorization: Bearer $ADMIN_TOKEN"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify neither response contains a password or password hash" $LINENO
[ "$ME_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me got $ME_STATUS: $ME_BODY" $LINENO
[ "$LIST_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users got $LIST_STATUS: $LIST_BODY" $LINENO

assert_no_password_exposure "GET /users/me" "$ME_BODY"
assert_no_password_exposure "GET /users" "$LIST_BODY"

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; registered customer has unique test email" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_6"
