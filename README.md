# myGym for iOS

Native SwiftUI client of [myGym](../myGym). Plan and status: [docs/PLAN.md](docs/PLAN.md) (Hungarian).
Working rules: [CLAUDE.md](CLAUDE.md).

## Try it

**Simulator** (Xcode 27): open `MyGym.xcodeproj`, pick a simulator, Run. On the empty Today screen choose
*Try with demo data* (the web's demo profile) or *Import a backup* (the web app's Settings → Export backup
(JSON), saved to Files). Demo mode without touching saved data: scheme → Run → Arguments → Environment
`MYGYM_DEMO=1`.

**iPhone** (connected or on the same Wi-Fi, unlocked; `scripts/renew.local.sh` holds its id):

    scripts/renew-on-iphone.sh --force          # build, sign and install
    scripts/install-renew-schedule.sh           # optional: re-sign twice a day before the 7 days run out

**Sync with your myGym server:** Today → Settings → *Connect to your server*, the address you open the web app at and the
code from the web app's Settings → *Pair the mobile app*. Workouts saved on the phone go up as soon as it can reach
the server (they wait on the phone meanwhile); what the web changes comes down when the app opens, every minute while
it is open, and on a pull to refresh. A phone that already has workouts the server does not is asked first.

## Tests

    scripts/test.sh          # GymKit (parity with the web's JavaScript, ~46,000 cases), sync against a real local
                             # myGym API (scripts/it-server.sh, a scratch folder; needs Node 22), UI tests, Release build
    scripts/sync-it.sh       # only the GymKit sync tests against the local API
    FAST=1 scripts/test.sh   # GymKit only, seconds
    TZ=America/Los_Angeles FAST=1 scripts/test.sh   # the same in another zone (the parity tests pin their own)
    zsh scripts/tests/renew-test.sh     # renew-on-iphone.sh against stubs (no phone, profile or Apple ID)
    sh scripts/tests/it-server-test.sh  # it-server.sh and test.sh: a busy port, an API that will not start

Without Node or the myGym repo the sync tests against the real API are skipped, and `test.sh` ends with
"ok, but SKIPPED: …"; a server that does not start (or a port another process answers) fails the run.

The parity goldens come from the web's own code: `node scripts/parity/<module>.mjs` (MYGYM_REPO defaults to
`~/Projects/myGym`); the catalogue from `node scripts/gen-catalogue.mjs`.
