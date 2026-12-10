# 015 · Independent verification of 014

main 038d561e plus local changes. 193/193 existing tests passed in an isolated copy using swift test --disable-sandbox with temporary module caches. Three additional reviewer tests in that copy failed as described below. git diff --check passed. build/r6-final.log records 15/15 historical UI passes. Inspected round6-sheet.png. No new UI run: simctl error 61. Generic iOS unsigned Release build using fresh temporary DerivedData failed during Observable macro expansion (plugin server malformed response). Release unverified independently.

Timed and last-working-set guards, cycle emptying and per-side drop model checks pass. External ownership partially fixed. Two replay scenarios and warm-up effort loss remain open. No real account or service involved.

## Claude prompt

```text
Fix the three reproduced issues in native myGym iOS audit 015. Preserve the uncommitted round-6 work.

1. P1 — Bind external rotation adoption to the pass the user confirmed. In MyGym/PlanView.swift and GymKit Sync.rotationOp/replay, capture the subject of the confirmation and validate it both on confirmation and on replay. Reproduce by approving adoption of external C/B, replacing it with a newer external A/C pass, then replaying the old adoption. The current save overwrites A/C. Require the current pass, pins and saved loop to survive this conflict. Cover successful adoption, cancellation, retry, an update while the dialog is open, and old queued operations lacking identity. Do not treat an adopt Boolean as approval for a different pass.

2. P1 — Preserve recovery data during operation replay. In Sync.replay, seed an unreadable queue with ids stored as the string "C,B". Replay an older ordinary rotation save. The current code replaces the queue before the user chooses recovery. Guard mutating rotation operations when Rotation.queueRecovery is true. Keep unrelated queued workout edits replayable. Test save, empty, newPass, fixedWeek and explicit discard. Verify that only recovery authorized for the current queue can discard it.

3. P2 — Avoid silently losing effort through Make warm-up. In History.makeWarmupAt and WorkoutView's set menu and context menu, reproduce with two work sets, the first completed at 60 kg × 8, RIR 0, failure true. Convert it to warm-up and back. Both effort markers disappear. Preserve recorded effort for a reversible conversion while keeping warm-ups excluded from working-set calculations, or explicitly confirm which values will be removed and make Cancel preserve the exact row. Cover RIR zero, RPE, failure, distinct L/R effort and an ordinary unrated set that needs no warning.

Use synthetic data and local replay fixtures. Run the package suite, affected UI tests and unsigned Release build. Report exact commands, counts and unverified checks. No full UI suite, real server, commit, push or deployment.
```
