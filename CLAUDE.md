# myGym for iOS

Native SwiftUI client of myGym (`~/Projects/myGym`, the owner's self-hosted gym tracker). It talks to the same
server as the web app and changes nothing on it. The plan, milestones and decisions: `docs/PLAN.md` (Hungarian).

## Layout

- `GymKit/` — all logic, no UI: a Swift package (`swift test` runs it on the Mac in seconds); the app compiles
  the same sources (`GymKit/Sources/GymKit` is a folder of the app target, not a package dependency).
- `MyGym/` — the app's screens. `MyGymUITests/` — the app tapped through in demo mode (`MYGYM_DEMO=1`).
- `Config/Base.xcconfig` — `APP_ID`; `Config/Local.xcconfig` (not in git) — the owner's `APP_ID`, `DEVELOPMENT_TEAM`.
- `MyGym.xcodeproj` is hand-written with folder-synchronized groups: a new file in a folder needs no project edit.

## Test-driven (the owner's rule)

1. Write the test first and run it: it must fail, for the reason you expect.
2. Write the least code that makes it pass; then tidy with the tests green.
3. A bug is fixed only after a test reproduces it.
4. Logic goes in GymKit, views only call it.
5. `scripts/test.sh` green before every commit and every install on the phone (`FAST=1`: GymKit only).
6. Anything that decides what is lifted next or reads a logged session back (progression, 1RM, finishing a
   workout) is checked against the web app's JavaScript (parity tests on generated profiles, docs/PLAN.md §2).
7. Screens get a UI test (demo mode); tapped elements get an `accessibilityIdentifier`.
8. Light and dark mode both: `testContrastInLightAndDarkMode` audits every tab.

## Working here

- UI text is English (as the web app); code, comments and commit messages English; docs/PLAN.md is Hungarian.
- Commits use the owner's own git identity, with no Claude co-author or attribution lines.
- The state document belongs to the web app too: never drop or reshape a field the app does not own; write
  only through the operation log (docs/PLAN.md §0).
- Install on the owner's iPhone: `scripts/renew-on-iphone.sh --force` (iPhone id in `scripts/renew.local.sh`,
  not in git); `scripts/install-renew-schedule.sh` keeps it signed (free Apple ID: 7 days, at most 3 own apps —
  Firka, mySleep and this one).
- A change on the myGym server side goes in myGym's own repo (`dev`, deployed only on the owner's word), in
  fork-owned files only; never here.
