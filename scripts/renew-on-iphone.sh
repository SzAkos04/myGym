#!/bin/zsh
# Re-signs and reinstalls myGym on the iPhone before the free Apple ID's 7-day signature runs out.
# launchd runs it twice a day (scripts/install-renew-schedule.sh); it does nothing until < 3 days are left.
# Manual run (first install too): scripts/renew-on-iphone.sh --force
# The iPhone's id lives in scripts/renew.local.sh (not in git): DEVICE=<from `xcrun devicectl list devices`>
# Copied from ~/Projects/firka-ios/scripts/renew-on-iphone.sh, without its second-app part.
set -uo pipefail

PROJECT_DIR=${0:A:h:h}
DEVICE=""
[[ -f ${0:A:h}/renew.local.sh ]] && source ${0:A:h}/renew.local.sh
[[ -n $DEVICE ]] || { print "Set DEVICE in scripts/renew.local.sh"; exit 1; }

settings=$(xcodebuild -project "$PROJECT_DIR/MyGym.xcodeproj" -target MyGym -showBuildSettings 2>/dev/null)
APP_ID=$(print -r -- "$settings" | awk -F' = ' '/ PRODUCT_BUNDLE_IDENTIFIER = /{print $2; exit}')
TEAM=$(print -r -- "$settings" | awk -F' = ' '/ DEVELOPMENT_TEAM = /{print $2; exit}')
RENEW_BEFORE=$((3 * 24 * 3600))
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
WORK="$HOME/Library/Caches/mygym-renew"
LOG="$HOME/Library/Logs/mygym-renew.log"
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

mkdir -p "$WORK"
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

left=$(( $(expiry) - $(date +%s) ))
if [[ ${1:-} != --force ]] && (( left > RENEW_BEFORE )); then
  log "ok: $(( left / 3600 )) hours left, nothing to do"; exit 0
fi
if ! xcrun devicectl list devices 2>/dev/null | grep "$DEVICE" | grep -qE 'connected|available'; then
  log "iPhone not reachable ($(( left / 3600 )) hours left)"
  (( left < 24 * 3600 )) && notify "Nem éri el a telefont, a myGym $(( left / 3600 )) óra múlva lejár. Legyen a telefon a Mac-kel egy Wi-Fi-n, feloldva."
  exit 1
fi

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
if ! xcrun devicectl device install app --device "$DEVICE" "$WORK/build/Build/Products/Release-iphoneos/MyGym.app" >> "$LOG" 2>&1; then
  log "install failed"; notify "A myGym megújítása nem sikerült (telepítés). Legyen a telefon feloldva."; exit 1
fi
rm -rf "$stash"
until_date=$(LC_TIME=hu_HU.UTF-8 date -r "$(expiry)" '+%b %-d. %H:%M')
log "done, valid until $until_date"; notify "myGym megújítva a telefonon, érvényes: $until_date"
