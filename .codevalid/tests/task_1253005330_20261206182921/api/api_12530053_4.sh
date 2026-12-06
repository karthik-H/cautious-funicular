#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
SUFFIX="$(date +%s%N)-$$"

# Given
cv_step Given "choose an identifier for a product that does not exist" $LINENO
MISSING_ID="nonexistent-product-${SUFFIX}"

# When
cv_step When "request nonexistent resource via GET /products/:id" $LINENO
cv_http GET "/products/${MISSING_ID}"
RESP_STATUS="$CV_HTTP_STATUS"
RESP_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify 404 not-found error in standard JSON shape" $LINENO
[ "$RESP_STATUS" = "404" ] || cv_fail "expected HTTP 404 for unknown resource got $RESP_STATUS" $LINENO
printf '%s' "$RESP_BODY" | jq -e 'type == "object" and (keys == ["error"]) and (.error | type == "object") and ((.error | keys | sort) == ["code", "message"])' >/dev/null 2>&1 \
  || cv_fail "expected {\"error\":{\"code\",\"message\"}} shape got: $RESP_BODY" $LINENO

ERR_CODE="$(printf '%s' "$RESP_BODY" | jq -r '.error.code')"
ERR_MSG="$(printf '%s' "$RESP_BODY" | jq -r '.error.message')"
[ "$ERR_CODE" = "NOT_FOUND" ] || cv_fail "expected not-found error code NOT_FOUND got \"$ERR_CODE\"" $LINENO
[ -n "$ERR_MSG" ] || cv_fail "expected non-empty human-readable error message" $LINENO

# Cleanup
cv_step Cleanup "no resources created by read request" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_12530053_4"
