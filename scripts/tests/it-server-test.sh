#!/bin/sh
# scripts/it-server.sh and scripts/test.sh with a port someone else answers and an API that will not start: no
# sign-up or write may reach the other instance, a failed start fails the run, a missing prerequisite is a visible
# skip. Stubs only (a fake repo, a fake listener, swift and xcodebuild that do nothing); no real server or phone.
#   sh scripts/tests/it-server-test.sh [folder holding the it-server.sh and test.sh to test]
SRC=${1:-$(cd "$(dirname "$0")/.." && pwd)}
T=$(mktemp -d); FPID=
trap '[ -n "$FPID" ] && kill $FPID 2>/dev/null; rm -rf "$T"' EXIT
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
PORT=34871
for p in $PORT $((PORT + 1)); do lsof -nP -iTCP:$p -sTCP:LISTEN -t >/dev/null 2>&1 && { echo "port $p busy; pick another"; exit 2; }; done

# An API that will not start (as node does on a taken port), in a repo that otherwise looks right.
mkdir -p "$T/repo/api/node_modules" "$T/repo/api/fork"
echo 'process.exit(1)' > "$T/repo/api/fork/sync-gateway.js"
# Another process answering on the port: everything is a 200 with a session cookie, and every request is written down.
cat > "$T/foreign.py" <<'PY'
import http.server, sys
class H(http.server.BaseHTTPRequestHandler):
    def _r(self):
        open(sys.argv[2], 'a').write(self.command + ' ' + self.path + '\n')
        self.send_response(200); self.send_header('Set-Cookie', 'gymsid=foreign; Path=/'); self.end_headers(); self.wfile.write(b'{}')
    do_GET = _r; do_POST = _r; do_PUT = _r
    def log_message(self, *a): pass
http.server.HTTPServer(('127.0.0.1', int(sys.argv[1])), H).serve_forever()
PY

start() {  # in a subshell: the return code and what it printed
  ( MYGYM_REPO=$1 IT_PORT=$PORT; . "$SRC/it-server.sh"; it_server_start > "$T/out" 2>&1; rc=$?; it_server_stop; exit $rc )
}

# 1. A port answered by another process.
python3 "$T/foreign.py" $PORT "$T/foreign.log" & FPID=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do curl -s http://127.0.0.1:$PORT/ >/dev/null && break; sleep 0.2; done
: > "$T/foreign.log"
start "$T/repo"; rc=$?
[ $rc = 2 ] && ok "a taken port is a failed start (2)" || bad "a taken port returned $rc: $(cat "$T/out")"
n=$(grep -c -v '^GET' "$T/foreign.log")
[ "$n" = 0 ] && ok "no sign-up or write reached the other instance" || bad "$n requests that change things reached it: $(tr '\n' ';' < "$T/foreign.log")"
kill $FPID; wait $FPID 2>/dev/null; FPID=

# 2. An API that does not start, with the port free.
start "$T/repo"; rc=$?
[ $rc = 2 ] && ok "an API that exits is a failed start (2)" || bad "an API that exits returned $rc"

# 3. No repo: a skip, said so.
start "$T/nothing"; rc=$?
[ $rc = 1 ] && grep -q SKIPPED "$T/out" && ok "missing prerequisites: a skip (1), shown" || bad "missing prerequisites: $rc, '$(cat "$T/out")'"

# 4. test.sh: a failed start fails the run before the UI tests; a skip passes and says SKIPPED at the end.
mkdir -p "$T/tree/scripts" "$T/tree/GymKit" "$T/bin"
cp "$SRC/test.sh" "$SRC/it-server.sh" "$T/tree/scripts/"
printf '#!/bin/sh\necho "stub swift $*" >> "%s/calls"\n' "$T" > "$T/bin/swift"
printf '#!/bin/sh\necho "stub xcodebuild $*" >> "%s/calls"\n' "$T" > "$T/bin/xcodebuild"
chmod +x "$T/bin/"*
( cd "$T/tree" && PATH="$T/bin:$PATH" MYGYM_REPO="$T/repo" IT_PORT=$PORT sh scripts/test.sh > "$T/run1" 2>&1 ); rc=$?
[ $rc != 0 ] && ! grep -q "ui tests" "$T/run1" && ok "test.sh: a failed server start fails the run (exit $rc)" || bad "test.sh went on after a failed start (exit $rc): $(tail -3 "$T/run1" | tr '\n' ';')"
( cd "$T/tree" && PATH="$T/bin:$PATH" MYGYM_REPO="$T/nothing" IT_PORT=$PORT sh scripts/test.sh > "$T/run2" 2>&1 ); rc=$?
[ $rc = 0 ] && tail -1 "$T/run2" | grep -q SKIPPED && ok "test.sh: a skip passes and says SKIPPED last" || bad "test.sh skip: exit $rc, last line '$(tail -1 "$T/run2")'"

# 5. Stopping the server it started does not turn a passing run into a failing one (test.sh runs under set -e).
( set -e; . "$SRC/it-server.sh"; (exec sleep 100) & IT_PID=$!; trap it_server_stop EXIT; true ) 2>/dev/null; rc=$?
[ $rc = 0 ] && ok "stopping the server keeps a passing run's exit 0" || bad "stopping the server made the run exit $rc"

echo "$pass passed, $fail failed"
[ $fail = 0 ]
