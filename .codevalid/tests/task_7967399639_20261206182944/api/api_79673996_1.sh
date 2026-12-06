#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
CASE_SUFFIX="$(date +%s%N)-$$"

USER_NAME="Alice ${CASE_SUFFIX}"
USER_EMAIL="alice-${CASE_SUFFIX}@example.com"
USER_PASSWORD="Password123!"

# Given
cv_step Given "prepare unused registration details for an anonymous user" $LINENO
[ -n "$BASE_URL" ] || cv_fail "BASE_URL must not be empty" $LINENO

# When
cv_step When "anonymous person registers with name, unused email, and password" $LINENO
REG_BODY="$(jq -n --arg name "$USER_NAME" --arg email "$USER_EMAIL" --arg password "$USER_PASSWORD" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
REG_STATUS="$CV_HTTP_STATUS"
REG_RESP="$CV_HTTP_BODY"

# Then
cv_step Then "verify account is created with single customer role and login returns it" $LINENO
[ "$REG_STATUS" = "201" ] || cv_fail "expected HTTP 201 from POST /auth/register got $REG_STATUS: $REG_RESP" $LINENO

reg_id="$(printf '%s' "$REG_RESP" | jq -r '.user.id // empty')"
reg_name="$(printf '%s' "$REG_RESP" | jq -r '.user.name // empty')"
reg_email="$(printf '%s' "$REG_RESP" | jq -r '.user.email // empty')"
reg_role="$(printf '%s' "$REG_RESP" | jq -r '.user.role // empty')"
reg_role_type="$(printf '%s' "$REG_RESP" | jq -r '.user.role | type')"
reg_has_roles="$(printf '%s' "$REG_RESP" | jq -r '.user | has("roles")')"

[ -n "$reg_id" ] || cv_fail "expected user.id in register response, got: $REG_RESP" $LINENO
[ "$reg_name" = "$USER_NAME" ] || cv_fail "expected user.name '$USER_NAME' got '$reg_name'" $LINENO
[ "$reg_email" = "$USER_EMAIL" ] || cv_fail "expected user.email '$USER_EMAIL' got '$reg_email'" $LINENO
[ "$reg_role_type" = "string" ] || cv_fail "expected single string user.role, got type '$reg_role_type'" $LINENO
[ "$reg_role" = "CUSTOMER" ] || cv_fail "expected user.role 'CUSTOMER' got '$reg_role'" $LINENO
[ "$reg_has_roles" = "false" ] || cv_fail "expected single role field without roles array, got: $REG_RESP" $LINENO

LOGIN_BODY="$(jq -n --arg email "$USER_EMAIL" --arg password "$USER_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_BODY"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from POST /auth/login got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

login_token="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
login_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.role // empty')"
login_role_type="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.role | type')"
[ -n "$login_token" ] || cv_fail "expected token from POST /auth/login got: $CV_HTTP_BODY" $LINENO
[ "$login_role_type" = "string" ] || cv_fail "expected single string role on login, got type '$login_role_type'" $LINENO
[ "$login_role" = "CUSTOMER" ] || cv_fail "expected login user.role 'CUSTOMER' got '$login_role'" $LINENO

cv_http GET /users/me -H "Authorization: Bearer $login_token"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me got $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

me_id="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.id // empty')"
me_name="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.name // empty')"
me_email="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.email // empty')"
me_role="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role // empty')"
me_role_type="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.role | type')"

[ "$me_id" = "$reg_id" ] || cv_fail "expected GET /users/me id '$reg_id' got '$me_id'" $LINENO
[ "$me_name" = "$USER_NAME" ] || cv_fail "expected GET /users/me name '$USER_NAME' got '$me_name'" $LINENO
[ "$me_email" = "$USER_EMAIL" ] || cv_fail "expected GET /users/me email '$USER_EMAIL' got '$me_email'" $LINENO
[ "$me_role_type" = "string" ] || cv_fail "expected single string role in GET /users/me, got type '$me_role_type'" $LINENO
[ "$me_role" = "CUSTOMER" ] || cv_fail "expected GET /users/me role 'CUSTOMER' got '$me_role'" $LINENO

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; registered user has unique test email" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_1"
