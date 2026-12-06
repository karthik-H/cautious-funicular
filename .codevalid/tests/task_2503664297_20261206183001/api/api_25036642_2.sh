#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
CASE_SUFFIX="$(date +%s%N)-$$"

ADMIN_TOKEN=""
DESC_ONLY="MissingNameDesc ${CASE_SUFFIX}"
NAME_ONLY="MissingDescName ${CASE_SUFFIX}"

login_admin() {
  local body
  body="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
  cv_http POST /auth/login "$body"
  [ "$CV_HTTP_STATUS" = "200" ] || cv_fail "admin login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
  ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
  [ -n "$ADMIN_TOKEN" ] || cv_fail "admin login returned no token" $LINENO
}

# Given
cv_step Given "sign in as admin and prepare incomplete product payloads" $LINENO
cv_prereq "authenticate seeded admin" $LINENO
login_admin

# When
cv_step When "admin tries to create products with missing name and then missing description" $LINENO
BODY_NO_NAME="$(jq -n --arg description "$DESC_ONLY" '{description: $description}')"
cv_http POST /products "$BODY_NO_NAME" -H "Authorization: Bearer $ADMIN_TOKEN"
NO_NAME_STATUS="$CV_HTTP_STATUS"
NO_NAME_BODY="$CV_HTTP_BODY"

BODY_NO_DESC="$(jq -n --arg name "$NAME_ONLY" '{name: $name}')"
cv_http POST /products "$BODY_NO_DESC" -H "Authorization: Bearer $ADMIN_TOKEN"
NO_DESC_STATUS="$CV_HTTP_STATUS"
NO_DESC_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify both creation attempts are refused and neither appears in product list" $LINENO
[ "$NO_NAME_STATUS" = "400" ] || cv_fail "expected HTTP 400 when name is missing, got $NO_NAME_STATUS: $NO_NAME_BODY" $LINENO
[ "$NO_DESC_STATUS" = "400" ] || cv_fail "expected HTTP 400 when description is missing, got $NO_DESC_STATUS: $NO_DESC_BODY" $LINENO

cv_http GET /products
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /products got $CV_HTTP_STATUS" $LINENO

if printf '%s' "$CV_HTTP_BODY" | jq -e --arg desc "$DESC_ONLY" 'any(.[]; .description == $desc)' >/dev/null 2>&1; then
  cv_fail "product with missing name unexpectedly appeared in product list" $LINENO
fi
if printf '%s' "$CV_HTTP_BODY" | jq -e --arg name "$NAME_ONLY" 'any(.[]; .name == $name)' >/dev/null 2>&1; then
  cv_fail "product with missing description unexpectedly appeared in product list" $LINENO
fi

# Cleanup
cv_step Cleanup "no products were created" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_25036642_2"
