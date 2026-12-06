#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"

# Given
cv_step Given "prepare health check target" $LINENO
[ -n "$BASE_URL" ] || cv_fail "BASE_URL must not be empty" $LINENO

# When
cv_step When "send GET /health to confirm service is running" $LINENO
cv_http GET /health

# Then
cv_step Then "verify successful health response without error object" $LINENO
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /health got $CV_HTTP_STATUS" $LINENO
printf '%s' "$CV_HTTP_BODY" | jq -e 'type == "object"' >/dev/null 2>&1 \
  || cv_fail "expected JSON object from GET /health got: $CV_HTTP_BODY" $LINENO

status_val="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.status // empty')"
[ "$status_val" = "ok" ] || cv_fail "expected .status == \"ok\" got \"$status_val\"" $LINENO

has_error="$(printf '%s' "$CV_HTTP_BODY" | jq -r 'has("error")')"
[ "$has_error" = "false" ] || cv_fail "expected no error object in health response got: $CV_HTTP_BODY" $LINENO

# Cleanup
cv_step Cleanup "no resources created by health check" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_12530053_1"
