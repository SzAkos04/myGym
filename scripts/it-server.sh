# Sourced, not run: starts the real myGym API (~/Projects/myGym, read only) on a scratch data folder with a profile
# signed up by password, and sets MYGYM_IT_URL and MYGYM_IT_COOKIE (that profile's web session). Nothing touches the
# real server. The caller's EXIT trap must call it_server_stop. Needs Node 22 and the repo's api/node_modules.
it_server_start() {
  REPO=${MYGYM_REPO:-$HOME/Projects/myGym}
  [ -x /opt/homebrew/opt/node@22/bin/node ] && PATH="/opt/homebrew/opt/node@22/bin:$PATH"
  command -v node >/dev/null && [ -d "$REPO/api/node_modules" ] || { echo "(no Node or no $REPO/api/node_modules: the server tests are skipped)"; return 1; }
  IT_PORT=${IT_PORT:-3456}
  IT_DATA=$(mktemp -d)
  (cd "$REPO/api" && DATA_DIR=$IT_DATA PORT=$IT_PORT UPSTREAM_PORT=$((IT_PORT + 1)) ORIGIN=http://localhost:$IT_PORT PASSWORD_LOGIN=1 \
    exec node fork/sync-gateway.js > "$IT_DATA/api.log" 2>&1) &
  IT_PID=$!
  MYGYM_IT_URL=http://localhost:$IT_PORT
  for _ in $(seq 50); do curl -sf $MYGYM_IT_URL/api/health > /dev/null && break; sleep 0.2; done
  curl -sf $MYGYM_IT_URL/api/health > /dev/null || { echo "the API did not start:"; cat "$IT_DATA/api.log"; return 1; }
  MYGYM_IT_COOKIE=$(curl -s -c - -H 'Content-Type: application/json' -d '{"name":"phone-it","password":"a long test passphrase 42"}' \
    $MYGYM_IT_URL/api/register/password | awk '$6 ~ /gymsid/ { print $6 "=" $7 }')
  [ -n "$MYGYM_IT_COOKIE" ] || { echo "sign-up failed:"; tail -5 "$IT_DATA/api.log"; return 1; }
  export MYGYM_IT_URL MYGYM_IT_COOKIE
}
it_server_stop() { [ -n "${IT_PID:-}" ] && { kill $IT_PID 2>/dev/null; wait $IT_PID 2>/dev/null; }; [ -n "${IT_DATA:-}" ] && rm -rf "$IT_DATA"; return 0; }
it_pair_code() { curl -s -X POST -H "Cookie: $MYGYM_IT_COOKIE" $MYGYM_IT_URL/api/pair/create | sed -n 's/.*"code":"\([^"]*\)".*/\1/p'; }
