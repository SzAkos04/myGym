# 010 · Running-workout bar, per-side rows, Finish

main at 038d561e plus local changes from rounds 1–4. Nothing committed, pushed, installed on a phone or deployed. Simulator "iPhone 11 Pro Max test" (iOS 27.1), standard text size, synthetic data only (demo seed in a fresh temp folder per test).

## 1 · The running workout is a bar above the tab bar — done

- **`RootView`** (MyGymApp.swift) adds a `RunningBar` modifier, which is iOS 26's `tabViewBottomAccessory`. On iOS 26.1+ it is switched by `isEnabled`, so it shows while a workout runs and the logger is hidden.
- **The bar** shows the workout's name and how long it has run, counted from `active.start` (the saved start) and redrawn every second. The whole bar is one button (`resume`) that opens the same workout.
- **Hiding it again** returns to the same tab and pushed screen: the tab's NavigationStack is untouched.
- **Home** drops its own Resume button. It still says "In progress · n/m sets", and the bar is the only Resume.
- **Sheets** cover the bar, and the full-screen logger hides it.
- **After finish or discard** the bar goes, because there is no active workout.
- **iOS 26.0:** the accessory cannot be switched off there, so it would stay as an empty bar between workouts. Not tried; the simulator is 27.1.

## 2 · Per-side strength sets are typed per side — done

**`Live.rowLayout(cfg, row)`** decides the layout from the row itself, not the exercise's name:

| Row | Layout |
|---|---|
| ordinary reps row | `single` |
| plain per-side reps set | `sides` |
| timed, cardio, drop set, rest-pause, or a drop/burst on either side | `panel` |

An ordinary exercise with "Unilateral" in its name stays `single`.

**WorkoutView.** A `sides` set is one numbered set with an L line and an R line. Each line has its own Previous (`prev-i-j-L/R`), weight and reps fields (`w-/r-i-j-L/R`, typed through `GymStore.setSideField`) and its own tick. Warm-ups keep W. Column headings show when any row of the exercise is typed in place.

**`History.previousSideLabels`** gives each side its own Previous:
- what that side did last time ("20 kg × 8", "0 kg × 8");
- "—" where that side has no history;
- if last time wasn't split by side, its whole line goes on the L line.

It shares one finder (`previousRows`) with `previousLabels`, so the matching is unchanged.

**The follow rule (`Live.setSideField`).** The left side's number follows onto the right only while the right still matches the left (untouched). A right side typed first keeps its own numbers.
- **Difference from the web:** the web follows whenever the right side isn't ticked. `WorkoutModel.setSideFieldMirrored` and `sideFollows` are unchanged and still match the web; only the store's call site adds the match check.

## 3 · Finish is one shape — done

The second, blurred oval was iOS 26's glass capsule, which the toolbar draws around each item group. The shots show it around Finish in both modes; the left group (Hide and the rest-timer menu) has the same capsule.

- **The fix:** `.sharedBackgroundVisibility(.hidden)` on the Finish `ToolbarItem` only.
- **A side effect, fixed:** without the capsule the item got narrower and the label wrapped to "Fin-ish". `FinishButton` now sets `.lineLimit(1).fixedSize()`.
- **Unchanged:** the pressed look (0.8 opacity), the 44-pt tap target, the identifier, the confirmation question and the save.

## Evidence (`build/shots/round4/`, contact sheets in `build/shots/`)

- **Finish, before and after:**
  - light and dark: `finish-before-light/dark.png`, `finish-after-light/dark.png`, side by side in `round4-finish.png`;
  - idle and pressed, from screen recordings (`finish-before.mp4`, `finish-after.mp4`): `finish-*-idle/pressed.png`, side by side in `round4-finish-pressed.png`.
- **Bar:**
  - `bar-History.png`;
  - `bar-History-the-end-of-the-list.png`: the last row is above the bar;
  - `bar-Plan-a-routine.png`: on a pushed screen.
- **Per-side rows:**
  - `per-side-typed-and-ticked.png`: R 17.5 × 7 and L 20 × 8, both ticked;
  - `per-side-History.png`: "L 20 kg × 8 · R 17.5 kg × 7";
  - `per-side-next-session-hu.png`: Previous "20 kg × 8" on L and "17,5 kg × 7" on R.
- **Keypad, taken by hand:** `per-side-hu-keypad-manual.png`. The Hungarian decimal pad is up, and the focused R field "17,5" and its Previous are above it. The test runner's own screenshot (`per-side-hu-keyboard.png`) does not show the keypad.

## Tests

**GymKit** (`cd GymKit && swift test`): 181 tests in 33 suites passed.
- New: `b2_theRowsOwnShapePicksItsLayout`, `b2_eachSideKeepsWhatWasTypedOnItAndATickedSideStaysTicked`, `b2_previousIsWrittenBesideEachSide`.
- `swift test --filter "ReviewFixTests/(a1_timed|b2_)"` (round 008's timed-pair test plus these three): 4 tests passed.
- With the old follow rule put back, `b2_each…` failed on "R keeps 17.5 × 6", then the new rule was restored.

**New UI tests**, run alone, each passing on its final run:

| Test | Runs |
|---|---|
| `testFinishIsOneShapeAndCancelKeepsTheWorkout` | Passed on the old Finish too (the flow was already right; only the look changed), then passed after the fix. |
| `testARunningWorkoutIsABarAboveTheTabsEverywhere` | Failed once: my "last row" check ran before the list was scrolled to the end. Then passed. |
| `testAPerSideSetIsTypedOnEachSide` | Failed once: it tapped the History tab while the summary was still closing. Then passed, and passed again with the on-screen keyboard. |

**Full UI suite: not completed on the final tree.** I started it with the usual 6 exclusions and stopped it at the owner's word ("Felesleges a teszt"). By then 29 tests had passed and 1 had failed:
- `testContrastInLightAndDarkMode`: 6 flags, all list text scrolled under the new bar in History and Plan, in light and dark mode.
- The test already skips text under the see-through tab bar; it now skips text under the bar the same way, while still checking the bar's own text. It compiles but has **not been rerun**.

**Release build** (unsigned, `generic/platform=iOS`): succeeded. `git diff --check`: clean.

## Not verified

- The contrast test after its change; the tests the stopped run never reached; iOS 26.0 (empty accessory).
- **VoiceOver and landscape:** how VoiceOver reads the bar and how it looks in landscape were not checked.
- **A non-split last time** puts its whole line on L. It shows on a first per-side session after bilateral history: Previous L "75 kg × 8" in the shots, from the demo's ordinary bench press.
- **Reps split in half:** per-side reps start as half the routine's reps (8 → 4 a side) through the existing `makeSideSet`; not changed here.

## Tracked separately (unchanged)

- **Round 008's four risks:**
  - the editor's − on a count above the cap saves one below what is shown;
  - Home and the expanded line read different set counts under a set-range progression;
  - `Plates.swift` `Int(...)` on extreme loads;
  - large drop-set allocation.
- **The six deferred largest-text (AX5) findings.**
