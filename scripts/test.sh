#!/bin/sh
# Everything that can be checked without the iPhone: the logic (GymKit, `swift test` on the Mac), then the
# app itself in the Simulator (MyGymUITests, demo mode, light and dark contrast), then a Release build for a
# real iPhone (unsigned, so it needs no phone or account).
#   FAST=1 scripts/test.sh            # GymKit only, while iterating
#   SIM="iPhone 17" scripts/test.sh   # another Simulator than "iPhone 11 Pro Max test"
set -eu
cd "$(dirname "$0")/.."
echo "== gymkit";  (cd GymKit && swift test --quiet)
[ -n "${FAST:-}" ] && { echo ok; exit 0; }

mkdir -p build
SIM=${SIM:-iPhone 11 Pro Max test}
echo "== ui tests on $SIM"
if ! xcodebuild test -project MyGym.xcodeproj -scheme MyGym -derivedDataPath build/sim CODE_SIGN_IDENTITY=- \
      -destination "platform=iOS Simulator,name=$SIM" -parallel-testing-enabled NO > build/ui-tests.log 2>&1; then
  grep -E "error:|contrast|Test Case .*failed|TEST FAILED" build/ui-tests.log | head -40; echo "(all of it: build/ui-tests.log)"; exit 1
fi
grep -E "Executed [0-9]+ tests" build/ui-tests.log | tail -1

echo "== Release build for iPhone"
xcodebuild build -project MyGym.xcodeproj -scheme MyGym -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath build/release CODE_SIGNING_ALLOWED=NO -quiet || { echo "RELEASE BUILD FAILED"; exit 1; }
echo ok
