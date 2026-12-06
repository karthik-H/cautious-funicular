#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
SEED_ADMIN_EMAIL="${SEED_ADMIN_EMAIL:-admin@example.com}"
CASE_SUFFIX="$(date +%s%N)-$$"

CUST_A_EMAIL="cust9a-${CASE_SUFFIX}@example.com"
CUST_A_TOKEN=""
CUST_B_NAME="Other User Nine ${CASE_SUFFIX}"
CUST_B_EMAIL="cust9b-${CASE_SUFFIX}@example.com"
CUST_B_ID=""

# Given
cv_step Given "register two customers and log in as the first customer" $LINENO
cv_prereq "register customer A" $LINENO
BODY_A="$(jq -n --arg name "Customer Nine A ${CASE_SUFFIX}" --arg email "$CUST_A_EMAIL" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$BODY_A"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer A registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO

cv_prereq "log in as customer A" $LINENO
LOGIN_A="$(jq -n --arg email "$CUST_A_EMAIL" --arg password "Password123!" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_A"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "customer A login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_A_TOKEN="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$CUST_A_TOKEN" ] || cv_fail "customer A login returned no token" $LINENO

cv_prereq "register customer B" $LINENO
BODY_B="$(jq -n --arg name "$CUST_B_NAME" --arg email "$CUST_B_EMAIL" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$BODY_B"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer B registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
CUST_B_ID="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$CUST_B_ID" ] || cv_fail "customer B registration returned no user.id" $LINENO

# When
cv_step When "logged-in customer requests the list of all users" $LINENO
cv_http GET /users -H "Authorization: Bearer $CUST_A_TOKEN"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify request is refused and no other users' data is returned" $LINENO
case "$LIST_STATUS" in
  2*) cv_fail "security violation: customer was allowed to list all users (HTTP $LIST_STATUS): $LIST_BODY" $LINENO ;;
esac

if printf '%s' "$LIST_BODY" | jq -e 'type == "array"' >/dev/null 2>&1; then
  cv_fail "security violation: GET /users returned an array to a customer: $LIST_BODY" $LINENO
fi

for needle in "$CUST_B_ID" "$CUST_B_EMAIL" "$CUST_B_NAME" "$SEED_ADMIN_EMAIL"; do
  if printf '%s' "$LIST_BODY" | grep -Fq "$needle"; then
    cv_fail "security violation: GET /users leaked other user data '$needle' to customer" $LINENO
  fi
done

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; registered test customers have unique emails" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_9"
