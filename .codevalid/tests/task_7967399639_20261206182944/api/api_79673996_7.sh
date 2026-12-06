#!/usr/bin/env bash
set -euo pipefail
source "${CODEVALID_ROOT:-.}/.codevalid/lib/cv.sh"

BASE_URL="${BASE_URL:-http://app:6713}"
DATABASE_URL="${DATABASE_URL:-file:/app/data/app.db}"
CASE_SUFFIX="$(date +%s%N)-$$"

NAME_A="Customer A ${CASE_SUFFIX}"
EMAIL_A="custa7-${CASE_SUFFIX}@example.com"
ID_A=""
TOKEN_A=""

NAME_B="Customer B ${CASE_SUFFIX}"
EMAIL_B="custb7-${CASE_SUFFIX}@example.com"
ID_B=""

# Given
cv_step Given "register customer A and customer B, and log in as customer A" $LINENO
cv_prereq "register customer A" $LINENO
BODY_A="$(jq -n --arg name "$NAME_A" --arg email "$EMAIL_A" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$BODY_A"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer A registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ID_A="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$ID_A" ] || cv_fail "customer A registration returned no user.id" $LINENO

cv_prereq "log in as customer A" $LINENO
LOGIN_A="$(jq -n --arg email "$EMAIL_A" --arg password "Password123!" '{email: $email, password: $password}')"
cv_http POST /auth/login "$LOGIN_A"
[ "$CV_HTTP_STATUS" = "200" ] || cv_fail "customer A login failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
TOKEN_A="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.token // empty')"
[ -n "$TOKEN_A" ] || cv_fail "customer A login returned no token" $LINENO

cv_prereq "register customer B" $LINENO
BODY_B="$(jq -n --arg name "$NAME_B" --arg email "$EMAIL_B" --arg password "Password123!" \
  '{name: $name, email: $email, password: $password}')"
cv_http POST /auth/register "$BODY_B"
[ "$CV_HTTP_STATUS" = "201" ] || cv_fail "customer B registration failed with HTTP $CV_HTTP_STATUS: $CV_HTTP_BODY" $LINENO
ID_B="$(printf '%s' "$CV_HTTP_BODY" | jq -r '.user.id // empty')"
[ -n "$ID_B" ] || cv_fail "customer B registration returned no user.id" $LINENO

# When
cv_step When "customer A attempts to read customer B's account details via account endpoints" $LINENO
cv_http GET "/users/me?id=${ID_B}&userId=${ID_B}" -H "Authorization: Bearer $TOKEN_A" -H "X-User-Id: $ID_B"
ME_STATUS="$CV_HTTP_STATUS"
ME_BODY="$CV_HTTP_BODY"

cv_http GET /users -H "Authorization: Bearer $TOKEN_A"
LIST_STATUS="$CV_HTTP_STATUS"
LIST_BODY="$CV_HTTP_BODY"

# Then
cv_step Then "verify only customer A's own details are returned and customer B's data is not disclosed" $LINENO
[ "$ME_STATUS" = "200" ] || cv_fail "expected HTTP 200 from GET /users/me got $ME_STATUS: $ME_BODY" $LINENO

got_id="$(printf '%s' "$ME_BODY" | jq -r '.id // empty')"
got_email="$(printf '%s' "$ME_BODY" | jq -r '.email // empty')"
got_name="$(printf '%s' "$ME_BODY" | jq -r '.name // empty')"
got_role="$(printf '%s' "$ME_BODY" | jq -r '.role // empty')"

[ "$got_id" = "$ID_A" ] || cv_fail "security violation: expected only customer A id '$ID_A' got '$got_id'" $LINENO
[ "$got_email" = "$EMAIL_A" ] || cv_fail "security violation: expected only customer A email '$EMAIL_A' got '$got_email'" $LINENO
[ "$got_name" = "$NAME_A" ] || cv_fail "security violation: expected only customer A name '$NAME_A' got '$got_name'" $LINENO
[ "$got_role" = "CUSTOMER" ] || cv_fail "expected customer A role 'CUSTOMER' got '$got_role'" $LINENO

for needle in "$ID_B" "$EMAIL_B" "$NAME_B"; do
  if printf '%s' "$ME_BODY" | grep -Fq "$needle"; then
    cv_fail "security violation: GET /users/me disclosed customer B data '$needle': $ME_BODY" $LINENO
  fi
  if printf '%s' "$LIST_BODY" | grep -Fq "$needle"; then
    cv_fail "security violation: GET /users disclosed customer B data '$needle': $LIST_BODY" $LINENO
  fi
done

case "$LIST_STATUS" in
  2*) cv_fail "security violation: customer A was allowed to call GET /users (HTTP $LIST_STATUS): $LIST_BODY" $LINENO ;;
esac

# Cleanup
cv_step Cleanup "no user-deletion endpoint exists; test customers have unique emails" $LINENO

echo "CODEVALID_TEST_ASSERTION_OK:api_79673996_7"
