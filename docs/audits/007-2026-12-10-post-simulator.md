# 007 · Post-simulator verification

main at 038d561e plus local changes. Waited for the implementer's final simulator pass. final2-ui.log records 31 executed, zero failures, ending at 17:51:42. No simulator work during that run. Own isolated swift test --disable-sandbox --package-path GymKit --scratch-path in /tmp: 175 tests in 33 suites, zero failures, two live-server cases skipped. git diff --check clean. CoreSimulator refused the reviewer's connection (61). Release success is reported by the implementer. Inspected save ledger snapshot, export replacement ordering, set formatting, volume formatting and tests. Viewed the archived Hungarian detail image confirming failure/RIR and decimal precision. A2–A5 verified at code/package level. A1 crash fixed for tested inputs; a count mismatch remains.

P2: MyGym/TodayView.swift:58, Pages.swift RoutineDraft.workingSets, History.swift:417 and buildWorkSets near 442. Isolated swiftc probe linked to this build, through Session.buildPlannedEntry. Config with mode time, side true, and sets 2/50/51/60: preview 2/50/51/60, generated left/right pairs 2/50/50/50. No source change. Regression test currently sets perSide, but isPerSide reads side.

## Claude handoff

```text
Fix the native iOS discrepancy between the scheduled preview and timed left/right workout generation. In MyGym/TodayView.swift:58 the preview uses RoutineDraft.workingSets. In GymKit/Sources/GymKit/History.swift around lines 417 and 442, buildWorkSets doubles the requested logical count and then applies the 100-row cap. With mode="time", side=true and sets=51, Home says 51 sets but Session.buildPlannedEntry generates 50 left/right pairs. The 60-set case also yields 50 pairs.

Apply the supported safety limit consistently in logical sets. Preserve valid imported counts, intact pairs and bounded allocation on extreme input. Keep the existing editor limit for new counts. In ReviewFixTests.a1_setCountsReadSafely replace the ineffective perSide fixture key with side, which History.isPerSide actually reads. Test 2, 50, 51, 60 and an extreme count. Assert the displayed logical count, generated left and right counts, and that each pair is complete. Exercise a synthetic scheduled routine through Home → Start. Rerun the affected tests and full GymKit package. Report exact results and anything not exercised. Preserve unrelated work. No commit, push or deployment.
```
