#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
CASE_SUFFIX="$(date +%s%N)-$$"

CUST_NAME="Customer Four ${CASE_SUFFIX}"
CUST_EMAIL="cust4-${CASE_SUFFIX}@example.com"
CUST_PASSWORD="Password123!"
CUST_ID=""
LOGIN_TOKEN=""

# Given
cv_step Given "register a customer account and log in to obtain a token" $LINENO
cv_prereq "register customer account" $LINENO
REG_BODY="$(jq -n --arg name "$CUST_NAME" --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_ID" ] || cv_fail "registration returned no user.id" $LINENO

cv_prereq "log in as the registered customer" $LINENO
LOGIN_BODY="$(jq -n --arg email "$CUST_EMAIL" --arg password "$CUST_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_BODY"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
LOGIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$LOGIN_TOKEN" ] || cv_fail "login returned no token" $LINENO

# When
cv_step When "logged-in customer requests their own account details" $LINENO
cv_http GET /users/me -H "Authorization: Bearer $LOGIN_TOKEN"
ME_STATUS="$CV_HTTP_STATUS"
ME_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify response returns the customer's own name, email, and role" $LINENO
[ "$ME_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me got $ME_STATUS: $ME_RESP" $LINENO

got_id="$(printf '%s' "$ME_RESP" | jq -r '.id // empty')"
got_name="$(printf '%s' "$ME_RESP" | jq -r '.name // empty')"
got_email="$(printf '%s' "$ME_RESP" | jq -r '.email // empty')"
got_role="$(printf '%s' "$ME_RESP" | jq -r '.role // empty')"

[ "$got_id" = "$CUST_ID" ] || cv_fail "expected id '$CUST_ID' got '$got_id'" $LINENO
[ "$got_name" = "$CUST_NAME" ] || cv_fail "expected name '$CUST_NAME' got '$got_name'" $LINENO
[ "$got_email" = "$CUST_EMAIL" ] || cv_fail "expected email '$CUST_EMAIL' got '$got_email'" $LINENO
[ "$got_role" = "CUSTOMER" ] || cv_fail "expected role 'CUSTOMER' got '$got_role'" $LINENO

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; registered customer has unique test email" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_4"
