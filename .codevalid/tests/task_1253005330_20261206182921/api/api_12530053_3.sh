#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "prepare malformed JSON request body" $LINENO
MALFORMED_BODY="{\"email\": \"broken-${SUFFIX}@example.com\", \"password\":"

# When
cv_step When "send malformed JSON body to POST /auth/login" $LINENO
cv_http POST /auth/login "$MALFORMED_BODY"
RESP_STATUS="$CV_HTTP_STATUS"
RESP_BODY="$CV_HTTP_BODY"
RESP_HEADERS="$(cat "$CV_HTTP_HEADERS_FILE" 2>/dev/null || true)"

# Then
cv_step Then "verify 400 standard JSON error shape with no HTML page or stack trace" $LINENO
[ "$RESP_STATUS" = "400" ] || cv_fail "expected HTTP 400 for malformed JSON got $RESP_STATUS" $LINENO

printf '%s' "$RESP_HEADERS" | grep -qi 'content-type:.*application/json' \
  || cv_fail "expected application/json Content-Type got headers: $RESP_HEADERS" $LINENO

printf '%s' "$RESP_BODY" | jq -e 'type == "object" and (keys == ["error"]) and (.error | type == "object") and ((.error | keys | sort) == ["code", "message"])' >/dev/null 2>&1 \
  || cv_fail "expected {\"error\":{\"code\",\"message\"}} shape got: $RESP_BODY" $LINENO

ERR_CODE="$(printf '%s' "$RESP_BODY" | jq -r '.error.code')"
ERR_MSG="$(printf '%s' "$RESP_BODY" | jq -r '.error.message')"
[ "$ERR_CODE" = "BAD_REQUEST" ] || cv_fail "expected invalid-input error code BAD_REQUEST got \"$ERR_CODE\"" $LINENO
[ -n "$ERR_MSG" ] || cv_fail "expected non-empty human-readable error message" $LINENO

if printf '%s' "$RESP_BODY" | grep -Eqi '<html|<!doctype|SyntaxError|at JSON\.parse|stack'; then
  cv_fail "expected no framework HTML or stack trace in response got: $RESP_BODY" $LINENO
fi

# Cleanup
cv_step Cleanup "no resources created by malformed request" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_12530053_3"
