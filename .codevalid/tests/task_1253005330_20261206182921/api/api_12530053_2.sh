#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
SEED_ADMIN_PASSWORD="${SEED_ADMIN_PASSWORD:-admin12345}"
SUFFIX="$(date +%s%N)-$$"
MARKER_DESC="invalid-product-${SUFFIX}"

# Given
cv_step Given "authenticate as admin and record existing products" $LINENO
cv_prereq "log in with seeded admin credentials" $LINENO
LOGIN_BODY="$(jq -n --arg email "$SEED_ADMIN_EMAIL" --arg password "$SEED_ADMIN_PASSWORD" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_BODY" 200
ADMIN_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$ADMIN_TOKEN" ] || cv_fail "failed to obtain admin token from /auth/login" $LINENO

cv_prereq "read products before invalid creation attempt" $LINENO
cv_http GET /products 200
BEFORE_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq 'length')"

# When
cv_step When "send POST /products with missing required name field" $LINENO
INVALID_BODY="$(jq -n --arg desc "$MARKER_DESC" '{description: $desc}')"
cv_http POST /products "$INVALID_BODY" -H "Authorization: Bearer ${ADMIN_TOKEN}"
RESP_STATUS="$CV_HTTP_STATUS"
RESP_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify 400 invalid-input error in standard shape and nothing created" $LINENO
[ "$RESP_STATUS" = "400" ] || cv_fail "expected HTTP 400 for invalid input got $RESP_STATUS" $LINENO
printf '%s' "$RESP_BODY" | jq -e 'type == "object" and (keys == ["error"]) and (.error | type == "object") and ((.error | keys | sort) == ["code", "message"])' >/dev/null 2>&1 \
  || cv_fail "expected {\"error\":{\"code\",\"message\"}} shape got: $RESP_BODY" $LINENO

ERR_CODE="$(printf '%s' "$RESP_BODY" | jq -r '.error.code')"
ERR_MSG="$(printf '%s' "$RESP_BODY" | jq -r '.error.message')"
[ "$ERR_CODE" = "BAD_REQUEST" ] || cv_fail "expected invalid-input error code BAD_REQUEST got \"$ERR_CODE\"" $LINENO
[ -n "$ERR_MSG" ] || cv_fail "expected non-empty human-readable error message" $LINENO

cv_http GET /products 200
AFTER_COUNT="$(printf '%s' "$CV_HTTP_BODY" | jq 'length')"
[ "$AFTER_COUNT" = "$BEFORE_COUNT" ] || cv_fail "expected product count to remain $BEFORE_COUNT got $AFTER_COUNT" $LINENO
FOUND_MARKER="$(printf '%s' "$CV_HTTP_BODY" | jq --arg desc "$MARKER_DESC" '[.[] | select(.description == $desc)] | length')"
[ "$FOUND_MARKER" = "0" ] || cv_fail "expected no product created with description $MARKER_DESC got $FOUND_MARKER" $LINENO

# Cleanup
cv_step Cleanup "no resources were created by the rejected request" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_12530053_2"
