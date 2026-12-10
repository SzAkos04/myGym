# 017 · Finish verification

Reviewed clean iOS main c69f3728, two commits ahead of local origin/ios. Web redesign 85da06d5. Reviewed commit diff, prior audit 015 replay-and-effort, 016 and the implementation report 015 finish-flow. The two 015 files are distinct.

Existing GymKit suite in isolated source copy: swift test --disable-sandbox with temp module caches, 209/209 in 34 suites. Four isolated assertions failed (the three previous replay/effort findings and the 8-warm-up case below). A fifth separate probe terminated at the Int conversion with 1e100. Combined-routine selection verified by inspecting FinishSheet and Live.finish. Historical r7-final log: 20/21; r7-pair log: 1/1. Inspected saved Finish and History screenshots. No live simulator, simctl error 61. Independent unsigned generic iOS Release build in fresh temporary DerivedData failed during Observable macro expansion: swift-plugin-server produced a malformed response. The committed diff has trailing whitespace in the implementation report at line 78. No application edits.

## Claude prompt

```text
Work only on native myGym iOS from c69f3728. Preserve the Finish save modes, both Discard entry points and the default-off routine update. Fix these reproduced or source-confirmed issues.

1. P1 — RoutineUpdate.preview can crash before the Finish sheet opens. Seed a routine exercise with warmupSets=1e100 and two working sets. Start it, convert the first warm-up to work, then open Finish. RoutineUpdate.swift:78 converts the stored Double to Int before bounding it. The isolated test traps. With warmupSets=8, the session starts with five warm-ups; converting one leaves four, but Update routine saves five for the next workout. Reuse the effective bounded count from session construction, apply the deliberate change once, and validate numeric source stamps before conversion or arithmetic. Test both fixtures from begin through preview, finish, and next start. With update off, preserve the original routine.

2. P2 — Combined routines cannot be selected independently. FinishSheet uses one Bool in WorkoutView.swift:829, and Live.finish applies all preview changes. Start R+Q, add one set to each, then try to update R only. Offer an independent default-off control per changed source routine and pass selected IDs through finish and sync. Assert that both workout edits reach History, only R’s template changes locally and on replay, and Cancel or Discard updates neither. Keep the single-routine flow simple.

3. P1 — In Sync.rotationOp/replay and PlanView, bind confirmed adoption to the external pass shown. Confirm C/B, receive a newer external A/C before replay, and replay the old adoption. A/C, its pins and the saved loop must survive. Test dialog-time updates, retries and legacy adoption operations without identity.

4. P1 — In Sync.replay, seed an unreadable queue with ids stored as the string "C,B", then replay an older ordinary rotation save. Preserve recovery data until discard is authorized for that specific queue. Cover mutating rotation operations and verify unrelated workout edits still replay.

5. P2 — In History.makeWarmupAt and both workout menus, prevent silent effort loss. With two work sets, convert a completed 60 kg × 8, RIR 0, failure=true row to warm-up and back. Preserve the effort for a reversible conversion or explicitly confirm its removal and leave the exact row intact on Cancel. Cover RPE and distinct left/right effort as well.

Use isolated synthetic data. Report before/after results, exact commands, test counts, and anything unverified. Run GymKit, focused UI coverage and an unsigned Release build. Leave the full UI suite, live services, commits, pushes and deployment out of this round.
```
