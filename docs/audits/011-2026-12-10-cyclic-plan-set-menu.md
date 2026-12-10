# 011 · Cyclic plan and set-number menu

Reviewed main 038d561e with unstaged app and GymKit changes and untracked tests and audits. Source review only. No tests or simulator run in this round. PlanView line 16 exposes Week. Today.routineIds and Live.finish already use Rotation. WorkoutView.SetLine displays the number; ExerciseHeader adds a separate warm-up. These are requested features. Round 010 remains historical evidence.

## Claude handoff

```text
Work only on native myGym iOS and its GymKit package. Preserve the current uncommitted changes. Read audit 010 before editing. Implement the following two features.

1. Cyclic split in Plan and Start Workout

In MyGym/PlanView.swift, let me choose Weekly or Cyclic. In Cyclic mode I can pick existing routines, arrange their order, and see which one is next. Use routine IDs so renaming a routine preserves its place. Show the next routine and its Start action on Home without requiring a weekday assignment. Keep the existing weekly plan available when switching back. Handle an empty sequence with a clear way to choose routines.

Reuse GymKit's Rotation.saveRotation, chooseRotation, chooseFixedWeek, Today.routineIds and the existing finish/refill path in Live.finish. Persist edits through the store and existing Sync.rotationOp replay path. Avoid a second cursor or a local-only preference. Check existing date overrides, pass boundaries and imported rotations before changing scheduling semantics.

Acceptance: with empty weekday assignments, configure Anterior → Posterior. Start Anterior, hide/resume, then discard. Anterior is still next. Finish Anterior once, wait several simulated days and relaunch. Posterior is next. Finish Posterior and verify Anterior is next for the following workout. A save retry must record one workout and advance once. Verify reordering and switching back to a previously configured weekly schedule.

2. Tap a set number to change the existing set

In MyGym/WorkoutView.swift, make the set number or W badge in SetLine open a native menu on a single tap. Offer Normal Set, Warm-up and Drop Set wherever supported, indicate the current choice, and support switching back. Keep the number visually compact with a 44 pt tap target and a meaningful VoiceOver label. Tapping the badge must not toggle completion, open the row editor or add a row.

Use WorkoutModel.phaseForSet, setType and setNumber as the source of truth. Warm-up is a phase. Drop Set uses the existing structured drop-set representation and editor. Convert the selected set in place through the store. Keep entered loads, reps, completion and side-specific data. If converting away from a drop set would discard recorded stages, preserve them or explicitly confirm that loss and support cancellation. Keep the saved routine unchanged. For paired or unsupported modes, respect the actual model and preserve pair integrity.

Acceptance: start a three-set exercise and enter values. Tap 1 → Warm-up. Verify W1, 1, 2 with exactly three sets. Change it back. Convert the second set to Drop Set, record a lighter stage, hide/resume, relaunch, finish and inspect History. Check both the base and drop values, the next workout’s Previous values, and warm-up treatment in progression and best-set summaries. Repeat on a per-side strength set with different L/R loads and check a timed L/R pair for regressions.

Use synthetic data and focused model/UI tests on “iPhone 11 Pro Max test”. Capture the cyclic plan, next routine on Home, and the set-number menu. Preserve round 010’s active-workout bar, independent side editing and Finish appearance. The stopped UI run reported 29 passes and one contrast failure; its edited assertion was only compiled. Keep that status explicit. Run only the focused checks for these changes. Report exact commands, counts, captures and anything unverified. No commit, push, deployment, physical-device install or live account.
```
