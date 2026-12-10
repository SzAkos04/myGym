# 021 · Manual targets, five tabs, Workout card, History records, Finish card, Saved summary, density

The implementation of the reviewer's 020 handoff. Base `main` 4afe41c5. Synthetic data only: the UI tests' demo,
tour and scratch profiles, and a throwaway local API (`scripts/it-server.sh` on port 3460, mktemp data dir). No live
service, no push, no deployment. The handoff said "no commit"; the owner's standing rule is to commit every change
locally under their own name without pushing, as rounds 1–8 were, and this round follows that rule.

The reviewer's own file (020) and its index line are left as they were written.

## What changed

| # | Change | Where (symbols) |
|---|---|---|
| 1 | **Manual targets.** A planned session starts from the routine's own weight, reps and seconds; no policy (linear, Greyskull, double, triple, old imports) raises anything. With "Last time's reps" each work set takes literally the same set from the newest earlier session logged the same way (`History.previousRows`). A per-side set copies only the sides that were done; an open side, a set not done then, or no history keeps the plan. Warm-ups are built afterwards on the rows that actually start, then back-off and the intensifier plan. `plan` is always `{"policy":"off"}`. Stored `prog`, `repsMin`, `setsMax` stay in the document but are not read. Progression controls and copy are gone: the Progression picker, rep range and max-sets rows, "what goes up" text, and the exercise page's "why" line. | `Session.buildPlannedEntry`, new `Session.fromLast`; `Today.routinePreview`, new `Today.firstWork`; `GymStore.nextLine`; removed `Brief.Up` / `nextWeight` / `goesUp`; `ExerciseConfigSheet`, `RoutineEditor`, `ExercisesView` |
| 2 | **Five tabs:** Workout, History, Plan, Exercises, Settings. Exercises is its own stack, the existing searchable library; routine editors still pick from it. Plan's top section has a labelled **Schedule** menu (current mode shown, Weekly / Cyclic checked inside; the fixed-week confirmation and the externally-managed lock unchanged) and a **My routines** row with its count plus a + to create, one tap to the full list (`RoutinesList`). Cyclic: "This round", its progress and the loop's Edit/Add are one header (`this-round`); "Up next" appears once, on its row. | `AppTab`, `RootView.screen`, `PlanView`, new `RoutinesList`, `RoutineActions`, `roundLabel` |
| 3 | **Workout card:** when, name, counts, Start and "Show exercises" are one rounded unit; the exercises open inside it, directly under Start (Reduce Motion: no animation). Empty Workout is its own row outside the card. RoundRow's next chip and its "Up next" word, and Plan's numbered next badge, use `Theme.onAccent` (black on dark mode's #FF8A5C, white on light mode's #A8360A). | `TodayView`, `RoundRow`, `PlanView` |
| 4 | **Density:** the set number chip is 36 × 34 pt in the cells' type (body semibold) and corner (7), so it matches the 34 pt weight/reps paint (was 32 × 28, subheadline). Single-line list rows in Settings and Plan no longer add `.frame(minHeight: 44)` on top of the list's own 44 pt row minimum. Plan's separate "This round" section is merged into the loop header. | `SetLine.badge` / `chip`, `SettingsView`, `PlanView` |
| 5 | **History:** the toolbar's Calendar is in the primary ink. Delete in a workout's detail is system red (role, confirmation and Cancel kept). Cards show records as an accent trophy badge ("2 PRs", spoken "2 personal records"). A workout's detail lists the records it set first (exercise and load), and each exercise header with a record carries a trophy "PR". | `LogView`, new `RecordsBadge`, `EarnedRecords`; `WorkoutDetail(canDelete:)` |
| 6 | **Finish** is a compact card centred over the workout (dimmed behind, toolbar covered, `.isModal` for VoiceOver; it scrolls inside the screen at large text). It offers the save choices that apply, then **Continue workout** and **Discard workout** (red, still confirmed). When the workout changed a routine's structure, a second step follows: one switch per routine, off by default, with the concrete diff ("2 → 3 sets") and **Save, keep the original** / **Save and update**, plus Back. Stale routines are named and left alone. The single save transaction is unchanged; templates never receive logged weights or reps. | `FinishCard`, `ChoiceStyle`, `WorkoutView` (fullScreenCover, `instantly`) |
| 7 | **Saved summary:** "Saving…", "Saved", "Not saved" (with Try again) or "Finished (demo, not saved)". Only after a durable save: three restrained accent stars (no bounce with Reduce Motion) and one success haptic, once. The card is History's own (name, day, time, volume, records, each exercise with its best set) and opens the workout's sets (no Delete there). A records row opens the records (heaviest-weight PRs and est. 1RM PRs) only when some were earned. With no completed sets the line says "Saved, with no sets completed." No workout count is shown (not reliably known across devices). | `SummaryView`, new `SummaryRecords` |

## Measured density, before → after (points, iPhone 11 Pro Max test, iOS 27.1, light)

Measured by `testRound9Measure` (prints every list row's frame) on the old build (a worktree at 4afe41c5 with only that
test added) and on this one, both with the tour profile (eight routines, five with long names, cyclic).

| Where | Before | After |
|---|---|---|
| Settings: "Rest timer after each set", "Connect to your server", Import, Export rows | 74 each | 52 each, the same as the LabeledContent rows (Weight unit, Version…) |
| Settings: "Rest between sets" (44-pt stepper) / "Planned sessions start from" (picker) | 74 / 89 | 74 / 89, unchanged: the control's own height, not a stacked frame |
| Plan top: separate "This round" section (61 + 100.3), then "The loop" header | first loop row at y 397.3 | Schedule 52 + My routines 52, merged "This round" header 64; first loop row at y 340.0 (57 higher) |
| Plan: My routines row | — (routines were at the bottom of Plan, 74 each) | 52, with + as a 44 × 44 target |
| Workout card: Start / Show exercises rows | 80 / 74 (separate list rows) | 50 / 44 inside one 350-wide card |
| Workout: Empty Workout, idle / with exercises shown | y 348.3 / 792.3 | y 322.3 / 598.0 (exercise lines 20.3 high + 8 padding, not 74-pt rows) |
| Set row: number menu, weight, reps, tick frames | 44 × 44, 64 × 44, 64 × 44, 44 × 44 | unchanged (the tap targets) |
| Set number chip paint (source, not measurable by XCUI) | 32 × 28, subheadline | 36 × 34, body semibold, matching the cells' 34-pt paint |
| Tab strip | y 813, h 83; 4 tabs 101 wide | y 813, h 83; 5 tabs 81 wide |
| Running bar / active-workout heading | 757 h 48 / 98 h 76.3 | the same |

Not changed, and reported rather than fixed: History cards (`.padding(14)` with a 12-pt stroke) and Exercise settings
were not re-measured; the template grid's 140-pt cards and Workout tab's "Rotation" block were left as they were.

## Commands and counts (all my own runs this session, 2026-12-10/11)

- `cd GymKit && swift test`: **225 tests in 37 suites, all passed** (218 at the start of this round). New:
  - `ManualTargetsTests` (6): a routine that earned an increase under every old policy (linear, Greyskull, double,
    triple, off), finished twice a day apart and restarted, starts at 60 kg × 5 × 3. The preview reads
    "3 sets × 5 @ 60 kg", Home's line uses the same builder, Previous shows "60 kg × 5". Start-from-last takes
    62.5 × 6 / 60 × 5 / 57.5 × 4 literally and switching back gives the plan. A per-side set with only L done keeps the
    plan's R. No history gives the plan. Warm-ups follow the rows that start. Four of the six fail on the old builder
    (checked with `git stash` of Session.swift).
  - `FinishFlowTests.aFailedThenRetriedFinishSavesUpdatesAndAdvancesOnce`: a failing write, Finish again, Try again
    while still failing, then twice after: one workout, the routine updated once (3 sets), the rotation one step on
    (`queueRemaining == [Q]`), the same after a restart. The existing `aRepeatedFinishSavesOnceAndUpdatesOnce` covers a
    double tap without a failure.
  - Removed with the code they tested: `whatGoesUpTodayComparesThePlanWithLastTime`, `BriefNextWeightTests`. The parity
    table now lists `buildPlannedEntry` and `buildCombinedEntries` as deliberately diverged from the web.
- UI tests (`build/r9*-ui.sh`: `xcodebuild test-without-building -only-testing:…`, scratch API on port 3460):
  - First run, 20 affected tests: 14 passed, 6 failed. The causes were the Schedule menu's blank-row tap, three old
    navigation-bar title checks, the four-tab expectation, Exercises' former back button, and one missing running bar.
  - After fixes: all re-run and passing. Final runs: 15 (13 pass, 2 test-side fixes), 3, 10, then 2, **all passing**.
  - New tests: `testRound9TabsPlanFinishSavedAndRecords`, `testFinishAtTheLargestText`, `testRound9Measure`
    (measurement only).
  - The audits now walk all five tabs: `testContrastInLightAndDarkMode`, `testEveryScreenHas44PointTargets` and
    `testTapTargetsAreAtLeast44Points` all pass.
  - Every test that ran, passing on its last run: testACoachsQueueIsShownReadOnlyUntilAdopted,
    testARoundOnPlanAndHomeAcrossItsBoundary, testARunningWorkoutIsABarAboveTheTabsEverywhere,
    testATemplatePreviewStartsNothingUntilStart, testATimedPerSideCountPastTheRowLimitAgreesFromHomeToTheWorkout,
    testAWholeWorkoutFromStartToTheNextPrescription (now asserts the next session is the *same*),
    testContrastInLightAndDarkMode, testDeleteGatingFinishQuestionsAndFieldEdges, testDiscardFromFinishAndFromTheTitle,
    testEveryScreenHas44PointTargets, testEveryTabOpens, testExercisesSearchAndAnExercisesPage,
    testFinishAsLoggedAndTheRoutineUpdate, testFinishAtTheLargestText, testNavigationAudit,
    testPlanTheWeekAndANewRoutine, testPreviousBesideEachSetAndCountsPerRoutine, testRound9Measure,
    testRound9TabsPlanFinishSavedAndRecords, testScreenTour, testSettingsIsATabWithItsOwnFlows,
    testSwipingTheSummaryAwayGoesHome, testTapTargetsAreAtLeast44Points, testTheExerciseLibrary,
    testTheRoutineEditorAtTheLargestText, testTheTabsStayPutWithAMinimizedWorkout.
  - **Not run:** the full UI suite (not approved), and the remaining tests that only use the changed `save()` helper (it
    now taps "Save, keep the original" when the routine step appears).
  - Intermittent: `testATemplatePreviewStartsNothingUntilStart` once found no running bar right after Hide, and passed
    on the rerun with no change. The bar is iOS's tab accessory, which this round did not touch. Recorded, not explained.
- `xcodebuild build -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO`: **succeeded**
  on the final code (binary 00:32).

## Screens (before → after), both themes

`build/shots/round9/before/` (old build) and `build/shots/round9/after/` (this build): 18 → 20 screens × light/dark
from `testScreenTour`, plus Finish at the largest text (two), part-ticked and empty. Inspected by eye:

- Workout card (dark): one rounded unit, with "Show exercises" inside it under Start.
- Saved with zero PRs (light): stars, "Saved", the card, exact volume once.
- A workout detail with 2 PRs: badge, records list, trophy on the exercise header, red Delete.
- Finish with 18 open sets (dark, after the elevated-background fix), and at the largest text scrolled to Discard.
- The long cyclic Plan (dark): Schedule menu, My routines 8, merged header, wrapped long names, "Up next" once.

Not inspected one by one: the remaining images, beyond the tour reaching each screen.

## Visual inspection versus source inference

- **Seen:** the screens listed above.
- **Measured:** the row frames in the table above.
- **Inferred from source, not seen:**
  - Contrast ratios. Next chip: black on #FF8A5C ≈ 9.0:1, white on #A8360A ≈ 6.6:1. The contrast audit passes on
    five tabs but its demo week is weekly, so the cyclic chip wasn't on screen in that test.
  - VoiceOver containment of the Finish card: `.isModal`, not tested with VoiceOver.
  - Reduce Motion: the stars and the disclosure have no animation, not toggled in a test.
  - The "Not saved" / Try again state on screen: GymKit-tested, no UI screenshot.
  - The demo state title.
- **Not done:** iOS 26.0 (no runtime on this Mac), a physical device, VoiceOver by hand.

## Remaining gaps

- A localized workout count on Saved was left out: the count isn't reliable across paired devices before sync.
- History cards and the template grid were not tightened.
- "Show exercises" expands inside the card; with very long routines the card grows with the list (no cap).
- The full UI suite has not been run on this round.
