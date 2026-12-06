#!/usr/bin/env bash
# CodeValid health check: starts the API against a throwaway SQLite database
# and verifies GET /health responds with {"status":"ok"}.
set -euo pipefail

cd "$(dirname "$0")/../.."

PORT="${PORT:-3999}"
export PORT
export DATABASE_URL="file:./healthcheck.db"
export JWT_SECRET="${JWT_SECRET:-healthcheck-secret}"

[ -d node_modules ] || npm ci --silent
rm -f healthcheck.db
npx prisma migrate deploy >/dev/null

npx tsx src/server.ts >/dev/null 2>&1 &
SERVER_PID=$!
trap 'kill "$SERVER_PID" 2>/dev/null || true; rm -f healthcheck.db' EXIT

for _ in $(seq 1 30); do
  if body=$(curl -fsS "http://localhost:${PORT}/health" 2>/dev/null); then
    if [ "$body" = '{"status":"ok"}' ]; then
      echo "CODEVALID_HEALTH_OK: $body"
      exit 0
    fi
    echo "Unexpected /health response: $body" >&2
    exit 1
  fi
  sleep 1
done

echo "API did not become healthy on port ${PORT}" >&2
exit 1
