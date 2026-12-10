# myGym iOS review history

| Round | Snapshot | Status |
|---|---|---|
| [001 · Native workout logging](001-2026-12-09-ios-workout-flow.md) | main, 0a8feaa | Requirements traced. Implementation and verification pending. |
| [002 · iPhone visual review](002-2026-12-09-ios-visual-review.md) | main, 0a8feaa + local changes | Four layout findings open. Archived screenshots reviewed. Fresh simulator pass pending. |
| [003 · Home spacing and tab navigation](003-2026-12-10-ios-navigation.md) | main, 038d561e | Round 002 carried forward. Home spacing and tab transitions await live verification. |
| [004 · Full native UX follow-up](004-2026-12-10-ios-ux.md) | main, 038d561e | Three store behaviors reproduced. Save confirmation P1. Previous layout findings open. Live simulator pass pending. |
| [005 · Verification of Claude’s fixes](005-2026-12-10-fix-verification.md) | main, 038d561e + local fixes | Five open findings, including two P1s. Full final UI rerun pending. |
| [006 · Consolidated handoff](006-2026-12-10-consolidated-handoff.md) | 004 + 005 | Original criteria and follow-up findings in one prompt. |
| [007 · Post-simulator verification](007-2026-12-10-post-simulator.md) | main, 038d561e + local fixes | Timed per-side count mismatch open. |
| [008 · Timed per-side counts](008-2026-12-10-timed-pairs.md) | main, 038d561e + rounds 1–3 | 007 mismatch fixed. Four residual risks, AX findings deferred. Full UI rerun due before release. |
| [009 · Active bar and unilateral entry](009-2026-12-10-active-bar-unilateral.md) | main, 038d561e + local changes | Active indicator, direct per-side editing and Finish appearance open. |
| [010 · Running-workout bar, per-side rows, Finish](010-2026-12-10-bar-sides-finish.md) | main, 038d561e + rounds 1–4 | All three done on the simulator. Full UI suite stopped by the owner (29 passed, contrast test flagged text under the bar; test adjusted, not rerun). |
| [011 · Cyclic plan and set-number menu](011-2026-12-10-cyclic-plan-set-menu.md) | main, 038d561e + local changes | Native plan editor and in-place set conversion requested. |
| [012 · Cyclic plan and set-number menu, done](012-2026-12-10-cyclic-plan-set-menu-done.md) | main, 038d561e + rounds 1–5 | Both done on the simulator: 186 GymKit tests, 13 focused UI tests incl. contrast (now passing). History screen, days passing in the UI and server sync not checked. |
| [013 · Web and iOS parity](013-2026-12-10-web-parity.md) | web 2c6ca535, iOS 038d561e + local changes | Rotation ownership, progress and set actions open. |
| [014 · Real round, ownership, set actions, done](014-2026-12-10-round-ownership-set-actions-done.md) | main, 038d561e + rounds 1–6 | Plan shows the live pass and never takes a coach's silently; Home follows the round across its boundary; the set number offers the web's actions, with drops per limb. 193 GymKit tests and 15 focused UI tests pass. Clock, server sync and VoiceOver not checked. |
| [015 · Replay and effort verification](015-2026-12-10-replay-and-effort.md) | main, 038d561e + local changes | Two replay overwrites and warm-up effort loss reproduced. |
| [016 · Finish options](016-2026-12-10-finish-options.md) | main, 038d561e + local changes | Finish as logged and optional source routine update requested. |
| [015 · Finish: as logged, update the routine, discard](015-2026-12-10-finish-flow.md) | main, f6ffa000 + round 7 | Finish is a sheet: as logged (open sets kept, counted for nothing), an optional structure-only routine update, Discard with one confirmation. 209 GymKit tests; the Finish UI tests and the local-API pairing test pass. |
| [017 · Finish verification](017-2026-12-10-finish-verification.md) | main c69f3728 | Preview crash, combined selection and the three replay/effort findings open. |
| [018 · Combined iOS handoff](018-2026-12-10-navigation-preview-and-status.md) | main c69f3728 | Template preview, set badges, tabs, connection indicator and all five 017 fixes. |
| [019 · Template preview, set chips, four tabs, connection cloud](019-2026-12-10-preview-tabs-cloud.md) | main c69f3728 + round 8 | 018 implemented with the five 017 fixes. 220 GymKit tests; all 30 affected UI tests pass; unsigned Release build succeeds. iOS 26.0 not checked (no runtime). |
| [020 · UI density and manual targets](020-2026-12-10-density-and-manual-targets.md) | main 4afe41c5 | Open. Dark next-chip contrast confirmed in source. Consolidated iOS change request. Current simulator unavailable. |
| [021 · Manual targets, five tabs, Finish card, Saved](021-2026-12-10-manual-targets-five-tabs-finish-card.md) | main 4afe41c5 + round 9 | 020 implemented. 225 GymKit tests; all 26 affected UI tests pass on their last run (3 new, one measurement-only); unsigned Release build succeeds. Full UI suite and iOS 26.0 not run. |
