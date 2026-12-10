# 012 · Cyclic plan and set-number menu — done

main at 038d561e plus local changes from rounds 1–5. Nothing committed, pushed, installed on a phone or deployed. Simulator "iPhone 11 Pro Max test" (iOS 27.1), standard text size, synthetic data only (demo seed in a fresh temp folder per test). Request: audit 011.

## 1 · Cyclic split — done

**GymKit**
- **`Today.upNext(S, today)`** names a cyclic split's next routine for Home when today holds none. It is the pass's next session, read on the pass's first day when that is later: a finished pass starts the next one the day after (`refillAfter`), and `Today.routineIds` is empty until then. It returns nil on a weekly plan and on a date made a rest day (`dayPlan[today] == "rest"`).
- No new state. The cycle is the existing `rotation` / `queue`. Every edit is a `Sync.rotationOp` through `store.apply`, so it is replayed onto the document and queued for the server like the web's own:
  - `choose` for Cyclic;
  - `save` for the order, by routine id;
  - `fixedWeek` for Weekly.
- Advancing is the existing `Live.finish` → `Rotation.refillAfter` path; discard never touches it.

**Plan tab (PlanView)**
- A Weekly / Cyclic segmented control at the top (`plan-mode`).
- **Weekly** shows the week as before.
- **Cyclic** lists the cycle in order (`cycle-<k>`), marking the next routine "Next" and the routines done in this pass "Done", with an "Edit cycle" button.
  - An empty cycle says what to do and offers "Choose routines" (`cycle-choose`).
  - The editor sheet: drag to reorder, swipe or − to remove, tap to add (`cycle-add-<id>`). Done saves once, and is disabled with nothing chosen.
- **Switching back to Weekly** leaves `week` as it was (chooseFixedWeek stops the pass; an external coach queue is left alone, as on the web).
- **Switching to Cyclic again** starts a new pass from the first routine.

**Home (TodayView)**
- With nothing planned today, the card shows the cycle's next routine under "Next in your cycle", with the same Start / Show exercises.
- When today's routine is the cycle's, the card is labelled "Next in your cycle" instead of "Today · …".

**Checked before changing anything**
- **Date overrides:** `effectiveRoutineIds` reads them first, and `upNext` also honours a rest override (found here: a test written first failed on it).
- **Pass boundaries:** after the last routine the new pass starts the next day. Home names its first routine before then, and starting it early is credited (start ≥ `since`).
- **Imported rotations:** `saveRotation` keeps an existing rotation's id, and the editor passes the existing label.

## 2 · The set number changes the set — done

**GymKit (Live)**
- **`SetKind`** is normal / warmup / dropset.
  - `setKind(row)` reads `phaseForSet` (via `isWarmupRow`) and `setType`; a rest-pause set gives nil.
  - `setKinds(cfg, row)` returns what the menu offers. Nothing is offered for a timed L/R row, because changing half of a pair would split it, nor for a rest-pause set. A drop set goes back to Normal before it can be a Warm-up (the web's `canBeWarmup`). Drop Set is offered only on reps sets that are not per side, the only place the structured stages are typed.
- **`changeSetKind`** converts in place:
  - warm-up ↔ normal through the existing `makeWarmupAt` / `makeWorkAt` (the row moves to the end of the warm-ups or to the first work set);
  - a drop set gets one stage at `nextDropWeight` (one weight step lighter) at the set's reps.
  - Weight, reps, tick and sides are kept.
- **Drop stages:** `setDropField`, `addDropStage` and `removeDropStage` edit them; removing the last stage makes the set normal.
- **`dropStagesLost`** counts what Normal would remove. The screen asks first ("Make it a normal set?", Remove drops / Cancel).
- **Row layout:** `rowLayout` has a new `drops` layout, so a drop set is typed in its row instead of the panel. Each stage is a line under the set (`dw-`/`dr-i-j-k`, − to remove), followed by "Add drop".
- The saved routine is untouched; only `active` changes.

**SetLine (WorkoutView)**
- The number is a native Menu with a Picker, so the current type is checked. It is `set-kind-i-j`, 44 × 44 pt.
- **VoiceOver** reads it as "Set 2, Drop Set", with the hint "Changes the set type".
- One tap opens only the menu: the tick, the row editor and the row count stay as they are (UI test).
- **The chip now fills the 44-pt cell** (it was 32 × 26), the same height as the weight and reps cells. A smaller chip under a 44-pt control failed the contrast audit: it measures the control's whole frame, chip edge and page colour included (two tries are recorded in the run log below).
- **Previous** is its own element again, wide as its column (`set-i-j`), so the row's swipe to delete still lands.

## Acceptance

| Check | Where | Result |
|---|---|---|
| Empty weekdays, cycle A → P, next on Home | GymKit `c1_aCycle…`, UI `testACyclicSplit…` | pass |
| Start, hide/resume, discard: still A | both | pass |
| Finish A, several simulated days later P | GymKit (4 days); UI after a relaunch the same day | pass |
| Finish P: A next for the following workout (the next day) | GymKit | pass |
| A save that fails and is retried: one workout, one advance | GymKit `c1_aSaveThatIsRetried…` (store, failing disk, relaunch) | pass |
| Reorder | GymKit by id; UI by dragging Push above Pull | pass |
| Back to a configured week | GymKit (week unchanged, no pass); UI (tomorrow's Push shown, nothing today) | pass |
| Renaming keeps the place | GymKit | pass |
| 1 → Warm-up: W1, 1, 2, still 3 rows; back | GymKit `d1_…InPlaceAndBack`; UI `testTheSetNumberChangesTheSet` (on Pull's 4-set first exercise: W1, 1, 2, 3) | pass |
| Set 2 → Drop Set, lighter stage, hide/resume, relaunch, finish | UI: stage typed, kept across hide/resume and relaunch, saved as `type: dropset` with the stage lighter than the set | pass |
| Base and drop values saved; next workout's Previous | GymKit: saved row keeps `type`/`drops`; next Previous reads "60×6 ↘ 47.5×6" | pass |
| Warm-up left out of best set and progression | GymKit: a 200 kg warm-up is not the best set (Session.bestSetOf). Progression's own warm-up filter (Progression.swift:166, 207) is unchanged and was not exercised here | pass / existing code |
| Per-side set with different L/R | GymKit: warm-up and back keep L 20 × 8 ✓, R 17.5 × 7; no Drop Set offered per side | pass |
| Timed L/R pair | GymKit: no menu on either row; UI `testATimedPerSide…` | pass |

## Commands and counts

```
cd GymKit && swift test                                   # 186 tests in 33 suites passed (5 new: c1 ×2, d1 ×3)
xcodebuild build-for-testing -project MyGym.xcodeproj -scheme MyGym -derivedDataPath build/sim \
  CODE_SIGN_IDENTITY=- -destination "platform=iOS Simulator,name=iPhone 11 Pro Max test" -quiet
xcodebuild test-without-building … -parallel-testing-enabled NO -resultBundlePath build/<name>.xcresult \
  -only-testing:MyGymUITests/MyGymUITests/<test> …
xcodebuild build -project MyGym.xcodeproj -scheme MyGym -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath build/release CODE_SIGNING_ALLOWED=NO -quiet   # succeeded; git diff --check clean
```

UI tests, in order of the runs (each with only the named tests):

| Run | Result |
|---|---|
| `r5-new`: the two new tests, first try | 0 / 2 passed: Home said "Today" for the cycle's routine (fixed in TodayView); the drop-set test read an older demo workout (test fixed: it now reads the last one and counts the demo's history) |
| `r5-new` again | 2 / 2 passed |
| `r5-reg`: 11 existing tests near the change | 8 / 11 passed. Failed: contrast (the new 44-pt number frame), `testEditingTheSetsOfAnExercise` (Previous element only 13 pt wide, too short to swipe), `testPreviousBeside…` (the Previous text had lost its on-screen label) |
| `r5-fix` ×2 | Previous fixed (wrapped element, full column), swipe passes; contrast still failing with a 32-pt chip under a 44-pt Menu |
| `r5-fix`: contrast alone, chip filling the 44-pt cell | 1 / 1 passed |
| `r5-final`: the 12 tests below, final build | **12 / 12 passed** (494.9 s) |

The final 12 are: `testACyclicSplitPutsItsNextRoutineOnHome`, `testTheSetNumberChangesTheSet`, `testAPerSideSetIsTypedOnEachSide`, `testEditingTheSetsOfAnExercise`, `testPreviousBesideEachSetAndCountsPerRoutine`, `testDeleteGatingFinishQuestionsAndFieldEdges`, `testARunningWorkoutIsABarAboveTheTabsEverywhere`, `testATimedPerSideCountPastTheRowLimitAgreesFromHomeToTheWorkout`, `testFinishIsOneShapeAndCancelKeepsTheWorkout`, `testAnAbsurdSetCountOpensExpandsAndStarts`, `testPlanTheWeekAndANewRoutine`, `testStartWorkoutShowsTodayAndATemplateAboveTheBar`. `testContrastInLightAndDarkMode` passed in the run before, on the same final build.

## Captures (build/shots/round5/)

`plan-cyclic-empty.png`, `plan-cyclic.png`, `plan-cyclic-reordered.png`, `home-next-in-the-cycle.png`, `set-number-menu.png`, `a-drop-set-s-stage.png`; contact sheet `build/shots/round5-sheet.png`. All from `r5-final`.

## Not verified

- **History screen:** the drop set's look in History. The saved document was checked, not the History screen.
- **Progression after a warm-up conversion:** the existing filter was not run end to end.
- **Days passing in the UI:** the simulator clock was not moved. Several days are simulated in GymKit; the UI test covers a relaunch on the same day.
- **Sync to a server:** the rotation ops' replay was run locally (`Sync.replay`), not against a paired server.
- **VoiceOver itself** (labels checked through XCUITest only), landscape, largest text.
- **Full UI suite:** not run (not asked; not a release).

## Round 010's status

- **Contrast:** `testContrastInLightAndDarkMode`, edited in round 4 and only compiled then, now passes (its bar exclusion and this round's chip change included).
- **Still open from 010:** the tests the stopped full run never reached; iOS 26.0's empty accessory.
- **Kept:** the active-workout bar, independent side editing and Finish's appearance — `testARunningWorkoutIsABar…`, `testAPerSideSetIsTypedOnEachSide`, `testFinishIsOneShape…`.

## Tracked separately (unchanged)

- **Round 008's four risks:**
  - the editor's − above the cap;
  - Home vs the expanded line under a set-range progression;
  - `Plates.swift` `Int(...)` on extreme loads;
  - large drop-set allocation.
- **The six deferred largest-text (AX5) findings.**
