# Sourced, not run: starts the real myGym API (~/Projects/myGym, read only) on a scratch data folder with a profile
# signed up by password, and sets MYGYM_IT_URL and MYGYM_IT_COOKIE (that profile's web session). Nothing touches the
# real server. The caller's EXIT trap must call it_server_stop. Needs Node 22 and the repo's api/node_modules.
# it_server_start returns 0 when its own instance answers, 1 when the prerequisites are missing (a visible skip),
# 2 when the start failed: a busy port, an API that did not come up, or a port answered by another process. It signs
# a profile up only after making sure the listener is the process it started: never on someone else's instance.
# Tests: sh scripts/tests/it-server-test.sh
it_listener() { lsof -nP -iTCP:"$1" -sTCP:LISTEN -t 2>/dev/null | head -1; }
it_server_start() {
  REPO=${MYGYM_REPO:-$HOME/Projects/myGym}
  [ -x /opt/homebrew/opt/node@22/bin/node ] && PATH="/opt/homebrew/opt/node@22/bin:$PATH"
  command -v node >/dev/null && [ -d "$REPO/api/node_modules" ] || { echo "SKIPPED: no Node or no $REPO/api/node_modules, so the server tests do not run"; return 1; }
  IT_PORT=${IT_PORT:-3456}
  for p in $IT_PORT $((IT_PORT + 1)); do
    pid=$(it_listener $p)
    [ -z "$pid" ] || { echo "SERVER START FAILED: port $p is taken by process $pid ($(ps -o comm= -p $pid 2>/dev/null)); set IT_PORT to a free one"; return 2; }
  done
  IT_DATA=$(mktemp -d)
  (cd "$REPO/api" && DATA_DIR=$IT_DATA PORT=$IT_PORT UPSTREAM_PORT=$((IT_PORT + 1)) ORIGIN=http://localhost:$IT_PORT PASSWORD_LOGIN=1 \
    exec node fork/sync-gateway.js > "$IT_DATA/api.log" 2>&1) &
  IT_PID=$!
  MYGYM_IT_URL=http://localhost:$IT_PORT
  for _ in $(seq 50); do
    kill -0 $IT_PID 2>/dev/null || break
    [ "$(it_listener $IT_PORT)" = "$IT_PID" ] && curl -sf $MYGYM_IT_URL/api/health > /dev/null && break
    sleep 0.2
  done
  kill -0 $IT_PID 2>/dev/null || { echo "SERVER START FAILED: the API exited:"; cat "$IT_DATA/api.log"; return 2; }
  owner=$(it_listener $IT_PORT)
  [ "$owner" = "$IT_PID" ] || { echo "SERVER START FAILED: port $IT_PORT is answered by process ${owner:-none}, not the API started ($IT_PID)"; return 2; }
  curl -sf $MYGYM_IT_URL/api/health > /dev/null || { echo "SERVER START FAILED: the API did not answer:"; cat "$IT_DATA/api.log"; return 2; }
  MYGYM_IT_COOKIE=$(curl -s -c - -H 'Content-Type: application/json' -d '{"name":"phone-it","password":"a long test passphrase 42"}' \
    $MYGYM_IT_URL/api/register/password | awk '$6 ~ /gymsid/ { print $6 "=" $7 }')
  [ -n "$MYGYM_IT_COOKIE" ] || { echo "SERVER START FAILED: sign-up failed:"; tail -5 "$IT_DATA/api.log"; return 2; }
  export MYGYM_IT_URL MYGYM_IT_COOKIE
}
it_server_stop() { [ -n "${IT_PID:-}" ] && { kill $IT_PID 2>/dev/null; wait $IT_PID 2>/dev/null || true; }; [ -n "${IT_DATA:-}" ] && rm -rf "$IT_DATA"; return 0; }
it_pair_code() { curl -s -X POST -H "Cookie: $MYGYM_IT_COOKIE" $MYGYM_IT_URL/api/pair/create | sed -n 's/.*"code":"\([^"]*\)".*/\1/p'; }
