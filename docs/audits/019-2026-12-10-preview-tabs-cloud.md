# 019 · Template preview, set chips, four tabs, connection cloud, and the 017 fixes

The implementation of the 018 handoff (which carries the five 017 findings). Base c69f3728. Synthetic data only: the
UI tests' demo/scratch profiles and a throwaway local API (`scripts/it-server.sh`, a mktemp data dir). No live service.

## What changed

| # | Change | Where |
|---|---|---|
| 1 | A template card opens a preview sheet: the routine name, its exercises in run order with warm-ups, working sets and target, built by the same `Session.buildCombinedEntries` Start uses (a timed L/R pair is one set). Start Workout sits pinned under the list (one tap; a second does nothing). Cancel and Edit start nothing. A running workout gets Resume instead. Round chips open the same preview. | `Today.routinePreview`, `TodayView.TemplatePreview` |
| 2 | The set number is a 32 × 28 pt continuous-rounded chip, semibold, centred in the unchanged 44 × 44 pt menu cell. | `WorkoutView.SetLine.badge` |
| 3 | Tabs are Workout, History, Plan and Settings, with Workout selected on launch. Settings has its own stack. Sync is pushed there (back returns to Settings); import, export and their alerts live on the Settings screen (`BackupImport`, also used by Home's Get started). The Settings toolbar button is gone. At the accessibility text sizes, the rest field moves under its label (it showed only "…" before). | `AppTab`, `RootView`, `SettingsView`, `SyncView(pushed:)` |
| 4 | A cloud replaces the old Settings button in Workout's top-right corner. Its states are synced, never synced, syncing (after 300 ms), changes waiting (after 300 ms), offline and signed out, each with its own symbol and an accessibility label, plus red for trouble. It is hidden in the demo, when unpaired, and when the profile's `connStatus` is false. A tap opens a panel with the state, server, last success ("Never" if none) and waiting count. The panel offers Sync now, Try again or Pair again, plus Details. It reuses the 60 s sync loop. | `SyncCloud` (GymKit), `SyncCloudButton` |
| 5 | Warm-ups are read through `History.warmupCount` (bounded, no Int trap) in both session construction and the preview. Source stamps are validated before any arithmetic; an unreadable one offers no update. | `History`, `RoutineUpdate` |
| 6 | Finish has one default-off switch per changed routine; `Live.finish(updateRoutines:)` takes routine ids. | `FinishSheet`, `Live`, `GymStore` |
| 7 | An adoption carries the identity of the pass it was confirmed for (`rotationId`, `since` and ids) and replays only onto that pass. A legacy adoption with no identity replays only onto a pass with the same sessions. Plan captures the pass when Use this rotation is tapped, and says so if a newer week arrived before confirmation. | `Sync.passIdentity` / `adoptsCurrentPass`, `PlanView` |
| 8 | While the queue is unreadable, no rotation operation applies. Only a discard carrying that exact raw queue removes it; workouts still replay. A legacy discard with no queue named now does nothing, so the user taps Discard again. | `Sync.replay`, `PlanView` |
| 9 | Making a set with RIR, RPE or failure (per side too) a warm-up asks first, and names what is removed. On Cancel the row stays untouched. | `History.effortLostAsWarmup`, both set menus |

## Commands and counts

- `cd GymKit && swift test`: **220 tests in 37 suites, all passed** (209 before). New tests:
  - `warmUpsPastTheCapAreCountedAsTheSessionStartedThem`: stored 8 and 1e100 → preview "5 → 4 warm-ups", saves 4, next start 4; with update off the template is unchanged.
  - `anUnreadableStampOffersNoUpdate`.
  - `eachRoutineOfACombinedSessionIsChosenOnItsOwn`: R+Q, only R chosen, both edits in History, only R changes locally and on replay.
  - `e3_anAdoptionTakesOnlyThePassThatWasConfirmed`: C/P confirmed, A/C arrives; covers retry, a same-sessions resend and legacy adoption.
  - `e3_anUnreadableQueueIsKeptUntilItsOwnDiscard`: "C,B" against nine operations plus a workout.
  - `WarmupEffortTests` (2), `TemplatePreviewTests`, `SyncCloudTests` (3).
- UI: `xcodebuild test-without-building … -only-testing:` for 30 affected tests (`build/r8-ui.sh`, reruns `build/r8b-ui.sh`). **All 30 passed**, the last 7 on reruns:
  - 4 server tests failed on the first run because the runner script didn't pass the scratch server's address to the test runner.
  - 2 needed test fixes: the card label changed from "Start X" to "X", and one alert-button query was ambiguous.
  - The cloud really was a 36 pt glass button; it is now a plain 44 × 44 pt button.
  - The tab test first used an empty workout, whose exercise picker covered the screen; it now uses the scheduled one.
  - The full UI suite was not run.
- New UI tests:
  - `testATemplatePreviewStartsNothingUntilStart`
  - `testTheTabsStayPutWithAMinimizedWorkout`
  - `testSettingsIsATabWithItsOwnFlows`
  - `testTheConnectionCloudInWorkoutsCorner`
  - `testMakingAnEffortfulSetAWarmUpAsksFirst`
  - `testTheSetNumberChipAndItsWholeTarget`
- Contrast (light/dark), 44 pt targets (`testEveryScreenHas44PointTargets`, `testTapTargetsAreAtLeast44Points`) and the largest-text workout test pass with no assertion changed.
- Release: `xcodebuild build -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO`: succeeded.

## Measurements (iPhone 11 Pro Max test, iOS 27.1, History at the top of its list)

| | Tab strip | Tab centres (x, y = 844) | Accessory |
|---|---|---|---|
| Idle | 0, 813, 414 × 83 | 75.5 · 163.2 · 250.8 · 338.5 | none |
| Minimized | 0, 813, 414 × 83 | identical | 21, 757, 372 × 48 (ends 8 pt above the strip) |
| After Discard | 0, 813, 414 × 83 | identical | gone, no empty strip |

The workout row reopened the workout from all four tabs, and each time Hide returned to the same tab. The set cell
measures 44 × 44 pt. Taps at its centre and at offsets (0.04, 0.04), (0.96, 0.96) and (0.04, 0.96) all open the
menu, and none ticks the set. The chip's centre lines up with the weight field's within 1 pt.

## Screenshots (`build/shots/round8/`)

- **Before/after:** `before-set-rows`, `before-set-number-menu`, `before-unilateral-drop`, then `after-set-chips-w1-to-10`, `after-set-number-menu`, `after-unilateral-drop`.
- **Template preview:** `preview`, `preview-dark-largest-text`.
- **Tabs:** `tabs-idle-history`, `tabs-minimized-history`, `tabs-after-discard-history`, `bar-on-settings`.
- **Settings:** `settings-tab`, `settings-dark-largest-text`, `settings-invalid-import`.
- **Cloud:** `cloud-healthy`, `cloud-healthy-panel`, `cloud-synced-ui-test`, `cloud-synced-panel-ui-test`, `cloud-trouble-panel`, `cloud-trouble-dark`.
- **Warm-up question:** `warmup-effort-question`.

The trouble cloud was captured by hand: the app was paired with the scratch server, the server was stopped, then Sync now was tapped.

## Not verified

- **iOS 26.0 fallback:** only the 27.0 and 27.1 runtimes are installed. On 26.0 the accessory can't be switched off, so an empty row may remain between workouts. This code path is unchanged.
- **Waiting and syncing states:** they are covered by `SyncCloudTests` but weren't captured on screen. The signed-out state was not shown on a device.
- **Invalid import:** checked by hand (a non-backup JSON placed in the simulator's Files storage), not in a UI test. Cancelling the picker is covered by a UI test.
- **Two-routine Finish switches:** covered by GymKit; there is no UI test with two routines.
- **Strong comparison:** no Strong reference image was in the repository, so the chip was sized against the existing logger only.
- **Not run:** the full UI suite and a physical device.

## Follow-up: the Workout tab while a workout runs

With a workout running, the tab showed only the workout's name, which could not be tapped. The templates and Empty
Workout were hidden by `if store.active == nil` (from 038d561e), so the preview's Resume could not be reached from a
card. Now the templates and the rotation stay; a card's preview offers Resume, never a second Start; the heading
(`active-workout`) opens the workout; Empty Workout stays hidden. `testATemplatePreviewStartsNothingUntilStart` covers
it. These 10 affected UI tests pass: preview, tabs, running bar, both 44 pt checks, contrast, summary swipe, timed per-side,
rotation round, and Previous.
Shots: `workout-tab-while-running`, `preview-while-running`, `workout-tab-running-paired`.
