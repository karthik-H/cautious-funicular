#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
CASE_SUFFIX="$(date +%s%N)-$$"

CUST_NAME="Customer Five ${CASE_SUFFIX}"
CUST_EMAIL="cust5-${CASE_SUFFIX}@example.com"

# Given
cv_step Given "register a customer so user accounts exist in the system" $LINENO
cv_prereq "register customer account" $LINENO
REG_BODY="$(jq -n --arg name "$CUST_NAME" --arg email "$CUST_EMAIL" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$REG_BODY"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

# When
cv_step When "request GET /users/me without a token and then with an invalid token" $LINENO
cv_http GET /users/me
NO_TOKEN_STATUS="$CV_HTTP_STATUS"
NO_TOKEN_BODY="$CV_HTTP_BODY"

cv_http GET /users/me -H "Authorization: Bearer invalid.token.value-${CASE_SUFFIX}"
BAD_TOKEN_STATUS="$CV_HTTP_STATUS"
BAD_TOKEN_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify neither unauthenticated request returns any account details" $LINENO
case "$NO_TOKEN_STATUS" in
  2*) cv_fail "security violation: GET /users/me without token succeeded (HTTP $NO_TOKEN_STATUS): $NO_TOKEN_BODY" $LINENO ;;
esac
case "$BAD_TOKEN_STATUS" in
  2*) cv_fail "security violation: GET /users/me with invalid token succeeded (HTTP $BAD_TOKEN_STATUS): $BAD_TOKEN_BODY" $LINENO ;;
esac

for label_body in "missing-token|$NO_TOKEN_BODY" "invalid-token|$BAD_TOKEN_BODY"; do
  label="${label_body%%|*}"
  body="${label_body#*|}"
  if printf '%s' "$body" | jq -e 'has("email") or has("role") or has("name") or has("id")' >/dev/null 2>&1; then
    cv_fail "security violation: $label response exposed account fields: $body" $LINENO
  fi
  if printf '%s' "$body" | grep -Fq "$CUST_EMAIL"; then
    cv_fail "security violation: $label response leaked customer email '$CUST_EMAIL'" $LINENO
  fi
  if printf '%s' "$body" | grep -Fq "$SEED_ADMIN_EMAIL"; then
    cv_fail "security violation: $label response leaked seeded admin email '$SEED_ADMIN_EMAIL'" $LINENO
  fi
done

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; registered customer has unique test email" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_5"
