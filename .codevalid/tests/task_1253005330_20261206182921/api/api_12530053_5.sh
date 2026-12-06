#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"
USER_EMAIL="errdist-${SUFFIX}@example.com"
USER_PASSWORD="Password123!"
USER_NAME="Error Distinction User ${SUFFIX}"

assert_standard_error() {
  local label="$1"
  local body="$2"
  local line="$3"
  printf '%s' "$body" | jq -e 'type == "object" and (keys == ["error"]) and (.error | type == "object") and ((.error | keys | sort) == ["code", "message"]) and (.error.code | type == "string" and length > 0) and (.error.message | type == "string" and length > 0)' >/dev/null 2>&1 \
    || cv_fail "expected standard {\"error\":{\"code\",\"message\"}} shape for ${label} got: ${body}" "$line"
}

# Given
cv_step Given "register a unique customer account to exercise 401, 403 and 409 responses" $LINENO
cv_prereq "register customer account" $LINENO
REG_BODY="$(jq -n --arg name "$USER_NAME" --arg email "$USER_EMAIL" --arg password "$USER_PASSWORD" '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY" 201
CUSTOMER_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$CUSTOMER_TOKEN" ] || cv_fail "expected token from customer registration" $LINENO

# When
cv_step When "trigger missing-authentication, forbidden-access and conflict errors" $LINENO
cv_http GET /users/me
STATUS_401="$CV_HTTP_STATUS"
BODY_401="$CV_HTTP_BODY"

cv_http GET /users -H "Authorization: Bearer ${CUSTOMER_TOKEN}"
STATUS_403="$CV_HTTP_STATUS"
BODY_403="$CV_HTTP_BODY"

cv_http POST /auth/register "$REG_BODY"
STATUS_409="$CV_HTTP_STATUS"
BODY_409="$CV_HTTP_BODY"

# Then
cv_step Then "verify 401, 403 and 409 statuses, shared error shape and distinct error codes" $LINENO
[ "$STATUS_401" = "401" ] || cv_fail "expected HTTP 401 for missing authentication got $STATUS_401" $LINENO
[ "$STATUS_403" = "403" ] || cv_fail "expected HTTP 403 for forbidden access got $STATUS_403" $LINENO
[ "$STATUS_409" = "409" ] || cv_fail "expected HTTP 409 for conflict got $STATUS_409" $LINENO

assert_standard_error "401 missing authentication" "$BODY_401" $LINENO
assert_standard_error "403 forbidden access" "$BODY_403" $LINENO
assert_standard_error "409 conflict" "$BODY_409" $LINENO

CODE_401="$(printf '%s' "$BODY_401" | jq -r '.error.code')"
CODE_403="$(printf '%s' "$BODY_403" | jq -r '.error.code')"
CODE_409="$(printf '%s' "$BODY_409" | jq -r '.error.code')"

[ "$CODE_401" != "$CODE_403" ] || cv_fail "expected distinct error codes for 401 and 403, both were \"$CODE_401\"" $LINENO
[ "$CODE_401" != "$CODE_409" ] || cv_fail "expected distinct error codes for 401 and 409, both were \"$CODE_401\"" $LINENO
[ "$CODE_403" != "$CODE_409" ] || cv_fail "expected distinct error codes for 403 and 409, both were \"$CODE_403\"" $LINENO

# Cleanup
cv_step Cleanup "no user deletion endpoint exists; unique test account is isolated by suffix" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_12530053_5"
