# 014 · The real round, its ownership, and the set number's actions

main at 038d561e plus local changes from rounds 1–6. Nothing committed, pushed, installed on a phone or deployed. The web working tree (`~/Projects/myGym`) was only read: its `git status` lists the same 34 entries as before. Simulator "iPhone 11 Pro Max test" (iOS 27.1), standard text size, synthetic data only. Behaviour reference: the local web tree's `Plan.jsx` (Schedule), `Home.jsx`, `QueueRow.jsx`, `lib/rotation.js`, and `Workout.jsx` (openSetMenu, addDropRow, side stages).

## What round 012 got wrong (fixed here)

- **The wrong source.** Plan listed the saved definition (`rotation.sequence`), not the live pass.
- **The coach's pass could be taken silently.** The cycle sheet's Done sent a plain `save`, which made any live queue this app's, a coach's included, with no confirmation.
- **The set menu was a type picker.** It changed a set's kind (Normal / Warm-up / Drop Set) instead of offering the web's actions. It also converted a warm-up into a drop set, seeded drops from the weight step alone, and had no drops per limb.

## 1 · The live round and who owns it

**GymKit (Rotation, Sync)**
- **`Rotation.ownership(S)`** is `.none` / `.managed` / `.external`, using Plan.jsx's rule: the pass is this app's only when its `rotationId` is the saved loop's id.
- **`Rotation.loopIds(S)`** is the live pass's ids, else the saved loop.
- **`adoptionReplacesOwn`** says whether adopting overwrites a different loop of your own.
- **`emptyLoop`** and **`discardRecovery`** are new.
- **`Sync.rotationOp(…, adopt:)`** marks an adoption.
- **Replay refuses ordinary edits to an external pass.** `Sync.replay` checks ownership on every replay and refuses `save` (unless `adopt`), `choose` (which then only sets the mode), `newPass`, `stop` and `empty`. An edit queued before a coach's new week arrived therefore cannot overwrite it either. `fixedWeek` already left external passes alone.
- **New ops:**
  - `empty`: stop the pass, keep the loop's id with an empty sequence, stay in Cyclic;
  - `discard`: only when the queue cannot be read.

**Plan (PlanView)**
- **A coach's pass:**
  - It shows "Rotation · Externally managed" as text, not the switch, plus an "Externally managed" tag.
  - Its rows come from the live pass, with their real states: done, Up next, a pinned day, later.
  - There is no Edit or Add.
  - "Use this rotation" asks first: "Use this rotation?", the web's text, plus "Your own loop gets replaced." when it would. Cancel changes nothing.
- **An unreadable queue** shows "This rotation couldn’t be read…" with "Discard it".
- **Your own loop:**
  - A "This round" card shows "1 of 3 done" and the upcoming routine, when a round is running and not waiting.
  - "The loop" has Edit and Add in its header, beside the list.
  - Each edit is the save: reorder by drag, take a routine out with the List's minus, add from a menu. It goes by routine id, so progress survives a reorder.
  - The footer says "n of m done this round." or "Next round starts Fri 11 Dec.".
  - "Start the loop over" or "Start the loop" appears depending on whether a pass runs.
  - "Also on fixed days" lists the weekdays that add a routine the loop lacks.
- **Leaving a running loop** for Weekly asks "Back to a fixed week?" (Cancel keeps the pass).
- **Taking out the last routine** keeps Cyclic chosen, with an empty loop.
- **CycleSheet** is gone.

## 2 · Following the cycle on Home

**`Today.startCard(S, today)`** decides what Start offers:

| Kind | Header | Button |
|---|---|---|
| `today` (scheduled on the week or a date) | "Today · Thursday 10 December" | Start |
| `cycle` (the round's next session, today's) | "Up next in your cycle · today" | Start |
| `waiting(day)` (a finished round, before the next one's first day) | "Round done · next round starts Fri 11 Dec" | Start early |

- **Rest days:** nothing is offered on a date made a rest day, an empty loop or a weekly rest day.
- **Starting early** counts for the new round: its `since` is after the last workout (GymKit test).
- **The round row (QueueRow.jsx), under Start:**
  - "Rotation" with "1 of 3 done this round" (a coach's week shows its label and "1 / 3");
  - one chip per session: done ones ticked and inert, the next one lit, a pinned one with its day;
  - any unfinished chip starts that routine, after the usual "Start …?";
  - a status line from `Rotation.roundStatus`: "Next: Pull Day, today" / "Next: …" / "Next round starts …" / "Round complete" / a pinned day.

## 3 · The set number's actions

**`Live.setActions(A, idx, i)`** (openSetMenu) decides what the number offers. Reps sets only; none for timed, cardio, timed L/R halves or rest-pause.

| Action | Offered when |
|---|---|
| Make warm-up | a working set that is not a drop or rest-pause set, while another working set remains |
| Count as working set | a warm-up (on a per-side exercise, only one split by side) |
| Add drop | a working set that is not rest-pause |

- **`makeWarmup` / `makeWork`** check the same list, so the long-press menu (which now uses it too) and any other caller cannot convert a timed set or the last working set.
- **`Live.addDrop`** (addDropRow) adds one stage per tap:
  - seeded from the last stage's load, else the set's;
  - lighter by the planned `intensifier.pct`, else 20%;
  - on `Plates.dropGrid` (bells or plates owned, else the exercise's step);
  - at the set's reps.
- **Per-side drops:**
  - Each limb gets its own stage from its own load (`addSideDrop`).
  - Stages are typed under their limb (`dw-/dr-i-j-k-L/R`), each limb's weight and reps edited alone (`setSideDropField`).
  - − removes the stage from both limbs, as the web does.
  - Base loads, reps, ticks and Previous are unchanged.
  - `rowLayout` keeps such a set in `sides` (a drop on one limb only, which the editor never makes, still opens the panel).
- **Previous per limb** includes its stages: "17.5 kg × 6 ↘ 12.5×6".
- **Deliberately not added:**
  - the web menu's "Taken to failure", "Rest-pause burst", Copy and Remove (iOS has Copy/Delete on swipe and long-press; failure has no iOS editor yet);
  - the web's undo toast after taking a routine out of the loop.

## Acceptance

| Check | Where | Result |
|---|---|---|
| A/B/C, saved A/B, live external C/B: Plan shows C/B and its states | GymKit `e1_anExternalQueue…`; UI `testACoachsQueue…` | pass |
| No ordinary edit claims or replaces it (save, choose, newPass, stop, empty) | GymKit (replay) | pass |
| Read-only presentation, adoption asks, Cancel keeps queue, pin and saved loop | UI (document compared before/after) | pass |
| Adoption keeps progress and pin | GymKit, UI | pass |
| External queue with no saved loop; unreadable queue (discard only, nothing started over it) | GymKit `e1_aQueueWithNoSavedLoop…`; UI (discard) | pass |
| This round, "1 of 3 done", upcoming routine; Home progress; out-of-order start | UI `testARoundOnPlanAndHome…`, GymKit `e2_aRound…` | pass |
| Last of a round: Home waits ("Round done · next round starts …", Start early), then on its first day | UI (first day simulated by moving today's workouts back a day and the round's start to today), GymKit with real dates | pass |
| Explicit rest day | UI (no Start), GymKit | pass |
| Early start: credited to the new round | GymKit `e2_theRoundBoundary…` | pass |
| Leaving a running loop asks; Cancel keeps it | UI | pass |
| Last routine removed: empty Cyclic, kept after a relaunch, weekdays kept | UI, GymKit `e2_theLastRoutine…` | pass |
| Reorder keeps progress, across a relaunch; same log gives the same document | UI, GymKit | pass |
| Make warm-up only while another working set remains; Count as working set; enforced in the edit | GymKit `f1_theMenuOffers…`; UI `testTheSetNumberOffers…` | pass |
| Timed set with a recorded time; one working set: nothing lost | GymKit | pass |
| Add drop appends; again appends; pct and grid | GymKit `f1_addDrop…`; UI (two stages, saved) | pass |
| Right 17.5 × 6, left 20 × 8, Add drop, one limb edited, saved, that workout in History, next Previous | UI `testAUnilateralDrop…`; GymKit `f1_aPerSideSet…` | pass |
| Warm-up out of best set and the next weight | GymKit `f1_warmUps…` (Session.bestSetOf, exWeights after finish) | pass |
| Round 010's bar, side editing, Finish; timed L/R pair | UI (existing tests, below) | pass |

## Commands and counts

```
cd GymKit && swift test                       # 193 tests in 33 suites passed: 10 new; round 012's 3 set-type tests replaced by them
xcodebuild build-for-testing -project MyGym.xcodeproj -scheme MyGym -derivedDataPath build/sim \
  CODE_SIGN_IDENTITY=- -destination "platform=iOS Simulator,name=iPhone 11 Pro Max test" -quiet
xcodebuild test-without-building … -parallel-testing-enabled NO -resultBundlePath build/<run>.xcresult \
  -only-testing:MyGymUITests/MyGymUITests/<test> …
xcodebuild build -project MyGym.xcodeproj -scheme MyGym -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/release CODE_SIGNING_ALLOWED=NO -quiet   # succeeded
git diff --check                              # clean
```

UI runs (each with only the named tests):

| Run | Result |
|---|---|
| `r6-new`: the 4 new tests, first try | 1 / 4 passed. Coach: the alert's button query matched twice (test scoped). Round: Finish tapped while the workout slid in after "Start …?" (test now waits). Unilateral: both limbs' first stages are 15 kg (the demo's 5 kg grid rounds 16 and 14 to 15), so the UI test now requires each to be lighter than its own limb; GymKit shows 30 / 17.5 seeding 25 / 15 |
| `r6-new` again (3 tests) | 2 / 3; the round test then stopped at the edit-mode minus (the List's own control is an image, not a button: test fixed; the row's name/state element no longer swallows it) |
| `r6-new`: the round test alone | 1 / 1 passed |
| `r6-final`: 15 tests on the final build | **15 / 15 passed** (658.4 s) |

The final 15: the four new (`testARoundOnPlanAndHomeAcrossItsBoundary`, `testACoachsQueueIsShownReadOnlyUntilAdopted`, `testTheSetNumberOffersWhatTheSetCanDo`, `testAUnilateralDropIsTypedUnderEachLimb`) and `testPlanTheWeekAndANewRoutine`, `testStartWorkoutShowsTodayAndATemplateAboveTheBar`, `testAPerSideSetIsTypedOnEachSide`, `testEditingTheSetsOfAnExercise`, `testPreviousBesideEachSetAndCountsPerRoutine`, `testDeleteGatingFinishQuestionsAndFieldEdges`, `testARunningWorkoutIsABarAboveTheTabsEverywhere`, `testFinishIsOneShapeAndCancelKeepsTheWorkout`, `testATimedPerSideCountPastTheRowLimitAgreesFromHomeToTheWorkout`, `testAnAbsurdSetCountOpensExpandsAndStarts`, `testContrastInLightAndDarkMode`. Round 012's two UI tests (`testACyclicSplit…`, `testTheSetNumberChangesTheSet`) were replaced by the new ones.

Removing the old CycleSheet also removed `DayItem`/`DaySheet` from PlanView.swift; they were restored from HEAD, byte-identical.

## Captures (build/shots/round6/)

All from `r6-final`:
- `plan-mid-round.png`: This round, 1 of 3 done, Pull Day up next, Leg Day done;
- `home-at-the-round-boundary.png`: "Round done · next round starts Fri 11 Dec", Start early;
- `home-on-the-round-s-first-day.png`;
- `plan-a-coach-s-queue.png`: read-only C/B with its pinned day, "Use this rotation";
- `set-number-menu.png`;
- `unilateral-drop-editor.png`: R 17.5 × 6, L 20 × 8 ticked, a stage under each limb, R's edited to 12.5;
- `unilateral-drop-in-history.png`: "L 20×8 ↘ 15×8 · R 17.5×6 ↘ 12.5×6".

Contact sheet: `build/shots/round6-sheet.png`.

## Not verified

- **Days passing in the UI:** the simulator clock was not moved. A round's first day was simulated by editing the document; GymKit covers real dates.
- **Sync with a server:** replay was run locally only, not against a paired server or a coach app writing a new week.
- **The web reading the iOS-written `empty` loop:** checked against `rotation.js`'s own empty-sequence path by reading the code, not run.
- **VoiceOver itself:** labels were checked through XCUITest only. Also not checked: landscape, largest text, the full UI suite.
- **Progression end to end** after a warm-up conversion: the next weight (`exWeights`) and best set are covered; a progression rule's next session is not.

## Tracked separately (unchanged)

- **Round 008's four risks.**
- **The six deferred largest-text findings.**
- **Round 010:** iOS 26.0's empty accessory.
