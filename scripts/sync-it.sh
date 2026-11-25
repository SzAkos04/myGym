#!/bin/sh
# Sync against the real myGym API (~/Projects/myGym, read only), run here on a scratch data folder: a profile
# signed up with a password, a pairing code from it, then GymKit's SyncLiveServerTests play the phone and the
# web against each other (docs/PLAN.md M4). Nothing touches the real server.
#   scripts/sync-it.sh            (MYGYM_REPO defaults to ~/Projects/myGym; needs Node and its api/node_modules)
set -eu
cd "$(dirname "$0")/.."
REPO=${MYGYM_REPO:-$HOME/Projects/myGym}
PORT=${PORT:-3456}
DATA=$(mktemp -d)
(cd "$REPO/api" && DATA_DIR=$DATA PORT=$PORT UPSTREAM_PORT=$((PORT + 1)) ORIGIN=http://localhost:$PORT PASSWORD_LOGIN=1 \
  exec node fork/sync-gateway.js > "$DATA/api.log" 2>&1) &
PID=$!
trap 'kill $PID 2>/dev/null; rm -rf "$DATA"' EXIT
URL=http://localhost:$PORT
for _ in $(seq 50); do curl -sf $URL/api/health > /dev/null && break; sleep 0.2; done
curl -sf $URL/api/health > /dev/null || { echo "the API did not start:"; cat "$DATA/api.log"; exit 1; }
COOKIE=$(curl -s -c - -H 'Content-Type: application/json' -d '{"name":"phone-it","password":"a long test passphrase 42"}' \
  $URL/api/register/password | awk '$6 ~ /gymsid/ { print $6 "=" $7 }')
[ -n "$COOKIE" ] || { echo "sign-up failed:"; tail -5 "$DATA/api.log"; exit 1; }
CODE=$(curl -s -X POST -H "Cookie: $COOKIE" $URL/api/pair/create | sed -n 's/.*"code":"\([^"]*\)".*/\1/p')
cd GymKit && MYGYM_IT_URL=$URL MYGYM_IT_CODE=$CODE MYGYM_IT_COOKIE=$COOKIE swift test --filter SyncLiveServerTests
