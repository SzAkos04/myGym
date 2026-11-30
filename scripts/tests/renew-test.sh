#!/bin/zsh
# scripts/renew-on-iphone.sh against stubs: xcodebuild, xcrun devicectl, security and osascript are fakes on PATH,
# the profiles folder, the work folder and the log are a scratch folder's. No real profile, phone or Apple ID is
# touched. Run: zsh scripts/tests/renew-test.sh
set -u
ROOT=${0:A:h:h:h}
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
STUB=$T/bin; mkdir -p $STUB "$T/profiles" "$T/work" "$T/state"
fail=0; pass=0
ok()  { pass=$((pass + 1)); print "ok   $1" }
bad() { fail=$((fail + 1)); print "FAIL $1"; [[ -f $T/log ]] && sed 's/^/     log: /' $T/log | tail -6 }

profile() {  # $1 file, $2 expiry epoch: a plain plist standing in for a .mobileprovision (security stub cats it)
  cat > "$1" <<P
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>Entitlements</key><dict><key>application-identifier</key><string>TEAM1.hu.test.mygym</string></dict>
<key>ExpirationDate</key><date>$(date -u -r $2 +%Y-%m-%dT%H:%M:%SZ)</date></dict></plist>
P
}
cat > $STUB/xcodebuild <<'S'
#!/bin/zsh
print -r -- "xcodebuild $*" >> $STUB_CALLS
if [[ "$*" == *-showBuildSettings* ]]; then print "    PRODUCT_BUNDLE_IDENTIFIER = hu.test.mygym"; print "    DEVELOPMENT_TEAM = TEAM1"; exit 0; fi
[[ -f $STUB_DIR/build-fails ]] && exit 65
# a build asks Xcode for a fresh 7-day profile and leaves the app
for a in "$@"; do [[ $prev == -derivedDataPath ]] && dd=$a; prev=$a; done
mkdir -p "$dd/Build/Products/Release-iphoneos/MyGym.app"
zsh -c "source $STUB_DIR/profile.zsh; profile '$MYGYM_RENEW_PROFILES/new-$RANDOM.mobileprovision' $(( $(date +%s) + 7 * 86400 ))"
S
cat > $STUB/xcrun <<'S'
#!/bin/zsh
print -r -- "xcrun $*" >> $STUB_CALLS
if [[ "$*" == "devicectl list devices"* ]]; then [[ -f $STUB_DIR/phone-away ]] || print "My iPhone   PHONE1   available (paired)"; exit 0; fi
if [[ "$*" == "devicectl device install"* ]]; then [[ -f $STUB_DIR/install-fails ]] && { print "ERROR: device locked"; exit 1; }; exit 0; fi
exit 0
S
print '#!/bin/sh\n[ "$1" = cms ] && cat "$4"' > $STUB/security
print '#!/bin/sh\necho "notify $*" >> "$STUB_CALLS"' > $STUB/osascript
chmod +x $STUB/*
print "DEVICE=PHONE1" > $T/local.sh
typeset -f profile > $T/profile.zsh

export STUB_CALLS=$T/calls STUB_DIR=$T MYGYM_RENEW_LOCAL=$T/local.sh MYGYM_RENEW_PROFILES=$T/profiles MYGYM_RENEW_WORK=$T/work \
  MYGYM_RENEW_LOG=$T/log MYGYM_RENEW_STATE=$T/state MYGYM_RENEW_PATH=$STUB:/usr/bin:/bin:/usr/sbin:/sbin PATH=$STUB:/usr/bin:/bin:/usr/sbin:/sbin
run() { : > $T/calls; zsh $ROOT/scripts/renew-on-iphone.sh "$@" > $T/out 2>&1; print $? }
installs() { grep -c "devicectl device install" $T/calls }
builds() { grep -c "xcodebuild .*-allowProvisioningUpdates" $T/calls }

# The phone's app runs out in two days: a renewal is due.
profile $T/profiles/old.mobileprovision $(( $(date +%s) + 2 * 86400 ))

# 1. The build works (a fresh profile lands on the Mac) and the install on the phone fails.
touch $T/install-fails
rc=$(run)
[[ $rc != 0 ]] && ok "a failed install is a failed run (exit $rc)" || bad "a failed install exited 0"
[[ -n $(ls $T/profiles/new-*.mobileprovision 2>/dev/null) ]] && ok "the Mac has a fresh profile now" || bad "no fresh profile"
grep -q "install failed" $T/log && ok "the log says the install failed" || bad "nothing in the log about the install"
grep -q "notify" $T/calls && ok "a notification about it" || bad "no notification"

# 2. The next scheduled run (no --force): the Mac's profile is fresh, the phone's is not. It must install again.
rm $T/install-fails
rc=$(run)
[[ $(installs) == 1 ]] && ok "the next run installs again" || bad "the next run did not install (calls: $(tr '\n' ';' < $T/calls))"
[[ $(builds) == 0 ]] && ok "without building again" || bad "it built again"
[[ $rc == 0 ]] && ok "and succeeds" || bad "exit $rc"
grep -q "installed" $T/log && ok "the log records the install" || bad "no install in the log"

# 3. Then: nothing to do until the phone's signature nears its end.
rc=$(run)
[[ $(installs) == 0 && $(builds) == 0 && $rc == 0 ]] && ok "after it, nothing to do" || bad "after it: rc $rc, installs $(installs), builds $(builds)"
grep -q "nothing to do" $T/log && ok "and the log says so" || bad "no 'nothing to do'"

# 4. A pending install while the phone is away: still pending, and the run says so.
profile $T/profiles/old.mobileprovision $(( $(date +%s) + 2 * 86400 ))
rm -f $T/state/*(N); rm -f $T/profiles/new-*(N)
touch $T/install-fails; run > /dev/null; rm $T/install-fails
touch $T/phone-away
rc=$(run)
[[ $rc != 0 && $(installs) == 0 ]] && ok "phone away: no install, failed run" || bad "phone away: rc $rc installs $(installs)"
rm $T/phone-away
rc=$(run)
[[ $(installs) == 1 && $rc == 0 ]] && ok "back in reach: the waiting install goes on" || bad "back in reach: rc $rc installs $(installs)"

print "$pass passed, $fail failed"
(( fail == 0 ))
