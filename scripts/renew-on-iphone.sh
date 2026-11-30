#!/bin/zsh
# Re-signs and reinstalls myGym on the iPhone before the free Apple ID's 7-day signature runs out.
# launchd runs it twice a day (scripts/install-renew-schedule.sh); it does nothing until < 3 days are left on the
# phone. What is on the phone is tracked apart from the Mac's profiles (a build gets the Mac a fresh profile even when
# the install then fails): $STATE/installed-until is when the app on the phone runs out (the last successful install),
# $STATE/install-pending a build not on the phone yet, which every later run installs until it is.
# Tests: zsh scripts/tests/renew-test.sh (stubs; no phone, profile or Apple ID).
# Manual run (first install too): scripts/renew-on-iphone.sh --force
# The iPhone's id lives in scripts/renew.local.sh (not in git): DEVICE=<from `xcrun devicectl list devices`>
# Copied from ~/Projects/firka-ios/scripts/renew-on-iphone.sh, without its second-app part.
set -uo pipefail

PROJECT_DIR=${0:A:h:h}
DEVICE=""
LOCAL=${MYGYM_RENEW_LOCAL:-${0:A:h}/renew.local.sh}   # a test points these at its own stubs and folders
[[ -f $LOCAL ]] && source $LOCAL
[[ -n $DEVICE ]] || { print "Set DEVICE in scripts/renew.local.sh"; exit 1; }

settings=$(xcodebuild -project "$PROJECT_DIR/MyGym.xcodeproj" -target MyGym -showBuildSettings 2>/dev/null)
APP_ID=$(print -r -- "$settings" | awk -F' = ' '/ PRODUCT_BUNDLE_IDENTIFIER = /{print $2; exit}')
TEAM=$(print -r -- "$settings" | awk -F' = ' '/ DEVELOPMENT_TEAM = /{print $2; exit}')
RENEW_BEFORE=$((3 * 24 * 3600))
PROFILES=${MYGYM_RENEW_PROFILES:-"$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"}
WORK=${MYGYM_RENEW_WORK:-"$HOME/Library/Caches/mygym-renew"}
LOG=${MYGYM_RENEW_LOG:-"$HOME/Library/Logs/mygym-renew.log"}
STATE=${MYGYM_RENEW_STATE:-"$HOME/Library/Application Support/mygym-renew"}
INSTALLED="$STATE/installed-until"   # epoch: when the app on the phone runs out
PENDING="$STATE/install-pending"     # "<epoch>\t<app path>": built and signed, not on the phone yet
export PATH=${MYGYM_RENEW_PATH:-/usr/bin:/bin:/usr/sbin:/sbin}

mkdir -p "$WORK" "$STATE"
log() { print -r -- "$(date '+%F %T') $*" >> "$LOG" }
notify() { osascript -e "display notification \"$1\" with title \"myGym\"" >/dev/null 2>&1 || true }

# The app's profiles: "<file>\t<expiry epoch>" per line
profiles() {
  local f id exp
  for f in "$PROFILES"/*.mobileprovision(N); do
    security cms -D -i "$f" 2>/dev/null > "$WORK/p.plist" || continue
    id=$(plutil -extract Entitlements.application-identifier raw "$WORK/p.plist" 2>/dev/null) || continue
    [[ $id == "$TEAM.$APP_ID" ]] || continue
    exp=$(plutil -extract ExpirationDate raw "$WORK/p.plist")
    print -r -- "$f"$'\t'"$(date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$exp" +%s)"
  done
}
expiry() { profiles | cut -f2 | sort -n | head -1 | grep . || print 0 }

# When the app on the phone runs out: the last successful install's, else (before this was kept) the Mac's profile.
on_phone() { [[ -s $INSTALLED ]] && cat "$INSTALLED" || expiry }
left=$(( $(on_phone) - $(date +%s) ))
reachable() { xcrun devicectl list devices 2>/dev/null | grep "$DEVICE" | grep -qE 'connected|available' }
unreachable() {
  log "iPhone not reachable ($(( left / 3600 )) hours left${1:-})"
  (( left < 24 * 3600 )) && notify "Nem éri el a telefont, a myGym $(( left / 3600 )) óra múlva lejár. Legyen a telefon a Mac-kel egy Wi-Fi-n, feloldva."
  exit 1
}
install() {  # $1 app, $2 its expiry: on the phone, recorded; or left pending for the next run
  if xcrun devicectl device install app --device "$DEVICE" "$1" >> "$LOG" 2>&1; then
    print -r -- "$2" > "$INSTALLED"; rm -f "$PENDING"
    log "installed, valid until $(date -r "$2" '+%F %H:%M')"
    notify "myGym megújítva a telefonon, érvényes: $(LC_TIME=hu_HU.UTF-8 date -r "$2" '+%b %-d. %H:%M')"
    return 0
  fi
  log "install failed; it stays pending ($PENDING) for the next run"
  notify "A myGym megújítása nem sikerült (telepítés). Legyen a telefon feloldva; a következő futás újra megpróbálja."
  return 1
}

# A build that did not reach the phone: install it, whatever the Mac's profiles say.
if [[ -s $PENDING && ${1:-} != --force ]]; then
  IFS=$'\t' read -r p_exp p_app < "$PENDING"
  if [[ -d $p_app ]] && (( p_exp > $(date +%s) )); then
    reachable || unreachable ", an install is waiting"
    log "installing the waiting build"
    install "$p_app" "$p_exp"; exit $?
  fi
  log "the waiting build is gone or expired: building again"; rm -f "$PENDING"
fi
if [[ ${1:-} != --force ]] && (( left > RENEW_BEFORE )); then
  log "ok: $(( left / 3600 )) hours left, nothing to do"; exit 0
fi
reachable || unreachable

log "renewing ($(( left / 3600 )) hours left)"
# Set the old profiles aside so Xcode has to request fresh 7-day ones; put them back if anything fails.
stash="$WORK/old-profiles"; rm -rf "$stash"; mkdir -p "$stash"
profiles | cut -f1 | while read -r f; do mv "$f" "$stash/"; done
restore() { mv "$stash"/*.mobileprovision(N) "$PROFILES/" 2>/dev/null; }

if ! xcodebuild -project "$PROJECT_DIR/MyGym.xcodeproj" -scheme MyGym -configuration Release \
     -destination "id=$DEVICE" -derivedDataPath "$WORK/build" -allowProvisioningUpdates \
     CURRENT_PROJECT_VERSION="$(date +%Y%m%d%H%M)" build >> "$LOG" 2>&1; then
  restore; log "build failed"; notify "A myGym megújítása nem sikerült (fordítás). Részletek: ~/Library/Logs/mygym-renew.log"; exit 1
fi
rm -rf "$stash"
app="$WORK/build/Build/Products/Release-iphoneos/MyGym.app"
new=$(expiry)
print -r -- "$new"$'\t'"$app" > "$PENDING"   # before the install: a failure leaves it for the next run
install "$app" "$new"
