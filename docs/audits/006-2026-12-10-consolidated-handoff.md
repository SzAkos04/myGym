# 006 · Consolidated iOS handoff

Combines rounds 004 and 005. No new test run. Round 004 describes the original symptoms at baseline; verify each against the current uncommitted implementation. Round 005 contains the latest open findings.

```text
Review the current native myGym iOS working tree on baseline 038d561e. Preserve the existing fixes and local changes. Address these findings with isolated synthetic fixtures.

1. P1 — Scheduled routine counts can terminate the app. MyGym/TodayView.swift:58 calls RoutineDraft.workingSets in GymKit/Sources/GymKit/Pages.swift:223. A backup with workouts: [], a scheduled routine, and an exercise with sets: 1e100 passes Backup.read. Int conversion traps before clamping. Handle out-of-range values before integer conversion or row allocation. Follow the same input through routine editing and History.buildWorkSets/loopCount so expanding or starting cannot reintroduce the crash. Preserve valid legacy counts and distinguish the editor limit from the supported read range. Test cold launch, expand and start with extreme finite, missing and ordinary counts. Use a disposable subprocess for the pre-fix trap.

2. P1 — Finish status can acknowledge the wrong write. In GymStore.swift:186–194, noteSaves reads lastFailed and newestDone under separate locks. A callback can read success for ticket N, the finish write N+1 can then fail, and the callback can observe N+1 with the stale success and clear finishTicket. This is a source-supported interleaving. Add a deterministic ledger test for an earlier successful edit followed by a failed finish, including a delayed main-actor callback. Read ticket and result in one locked snapshot and use it for the decision. Check no Saved state or success feedback until a successful local write containing the finished workout, and exactly one workout after retry and restart.

3. P2 — Saved set detail lost effort information. MyGym/LogView.swift, WorkoutDetail, now uses History.previousText around line 280. For a recorded 102.25 kg × 8 set with failure=true and rir=0, History now displays the precise load but drops F and RIR 0. Preserve recorded failure and RIR/RPE, including per-side effort, alongside localized load precision. Preserve drop/rest-pause and timed/cardio labeling. Verify through History → workout detail with en_US and hu_HU fixtures. Keep the compact Previous column independent of the detailed historical label.

4. P2 — A failed export removes the previous staged export. GymStore+Sync.swift:96–106 removes export/ before writing the replacement. Export once successfully, inject a write failure on the next export, then read the first URL. It has disappeared. Preserve the last successful file until the new one has been written successfully. Test first export, failed replacement across the same and different filenames, retry and readable contents. Preserve the on-demand Settings export and its error UI.

5. P3 — The Hungarian history screenshot shows 3.2 t beside 102,25 kg. Localize the displayed volume in LogView.WorkoutCard and Stats.volumeText (Pages.swift:166), preserving unit semantics and rounding. Test en_US and hu_HU, kg and lb.

Original acceptance criteria follow. The original symptoms below are historical. Verify the current implementation first and preserve working fixes.

Review and fix the native myGym iPhone app. Baseline reviewed: main at 038d561e. Verify the current checkout and preserve existing work. Use an isolated synthetic profile on “iPhone 11 Pro Max test”. Use the supplied Strong screens and build/shots as design references. Record actual runtime, appearance, text size, data and scroll position for comparable before/after captures.

Priority fixes

1. P1 — Honest finish confirmation. GymStore.swift, commit (151) and finish (255), and WorkoutView.swift, SummaryView (557–563). Persist an active workout, reject subsequent state.json writes with FaultyDisk, finish it and reopen the same directory. The store produces a summary while the restarted app still has the active workout and no completed record. The summary unconditionally says Saved and emits success feedback. Show the real local save state, keep the in-memory result recoverable, and offer retry for recoverable write failures. Success must correspond to the finished snapshot reaching disk. Test pending, failure, retry and restart, with exactly one completed workout. Keep local saving independent of server availability.

2. P2 — Preserve an in-progress session note. ExercisesView.swift, ExerciseDetail (169–172), writes only on disappearance. Type a note, background and terminate the app with the detail still open, then relaunch. Check that the exact latest text is on the correct exercise and survives finishing. Persist the draft through the existing active-workout path. Test edits, clearing, and dismissal. The original termination sequence still needs UI reproduction.

3. P2 — Rest extension. GymStore.addRest (GymStore.swift:249) adds to the old deadline. RestLine still offers +30 s after expiry. With an end time 45 seconds in the past, tapping +30 s leaves the timer expired. Extend a running rest from its deadline and an expired rest from now. Test both with controlled times and verify the displayed countdown and local notification agree.

4. P2 — Backup import and export. TodayView.swift:144–159 and GymStore.importBackup:301–308. Import invalid JSON or a top-level array into a populated local profile. The replacement question precedes validation. Read once, validate before offering replacement, retain valid bytes until confirmation and surface read/validation failures accurately. Test cancel, invalid, valid replacement and unchanged data after failure. Separately, SettingsView calls backupFile() during view construction; GymStore+Sync.swift:96–100 writes a file then returns nil on failure, silently removing Export. Prepare the file on explicit export, show a retryable error on failure, and test that opening Settings performs no export write.

5. P2 — History set numbering. LogView.swift, WorkoutDetail (247–255), uses the raw row offset. Save one warm-up and two work sets. The live labels W, 1, 2 become W, 2, 3 in History. Share the numbering rules and check multiple warm-ups and timed left/right pairs. Preserve recorded loads and reps.

6. P3 — Actions and confirmations must match their effects. WorkoutView.SetLine (361–369) offers Delete even when Live.removeSetAt (109–116) refuses removal of the final logical set. Gate both swipe and menu actions using the same rule and test deletion with one and two sets, including a paired set. WorkoutView's finish alert (125–135, 166–171) describes leaving out unfinished sets when zero completed sets make that action unavailable; an empty workout can also show “Nothing ticked yet” with “Every set is ticked.” Test zero rows, zero ticked, partial and complete. Keep the existing intentional empty-workout save path. PlanView.swift:70–73 says deleting a routine makes its scheduled days rest days, but Plan.deleteRoutineOps preserves other routines on a shared day. Correct the copy and test a day with A+B after deleting A.

Carry forward the six open layout and navigation items

7. Routine editor, PlanView.swift:142–162. At largest Dynamic Type put the counter below the name. The current VStack still contains the original HStack. At standard sizes keep the inline counter, show the set count once and put repeated progression detail in the existing detail view. Preserve per-routine counts and pyramids. Test a long title, counter geometry, both buttons and save/cancel.

8. Live logging, WorkoutView.swift. Align Set, Previous, load, reps and completion. Reduce the painted field height while retaining 44-point tap targets. Tighten heading and Add Set spacing. Keep setup notes visible and put automatic progression explanations in details. Distinguish open and completed in grayscale. Preserve inline Previous while typing, specialized modes, swipe, rest, VoiceOver and large text. Report before/after row pitch and fully visible rows using the same fixture.

9. Home preview, TodayView.swift. Collapse the long daily prescription to a short summary with an expand action. Keep one-tap empty and scheduled starts. With five exercises and two templates at standard text size, at least one complete template card should fit above the tab bar. Expand to verify every prescribed exercise remains accessible.

10. History cards, LogView.swift. Size Best Set to its content and give exercise names the remaining width. Check long names sharing a prefix, a localized decimal load and large text. Keep full details reachable.

11. Home top spacing. Capture cold launch, return from another tab and Settings dismissal for blank, scheduled, rest-day and active-workout profiles. Measure the top safe-area edge to Start or Resume. Put the primary action directly below a compact heading, preferably fully inside the top third of the usable viewport in ordinary populated states. Preserve actionable storage and sync warnings.

12. Bottom navigation, RootView in MyGymApp.swift. Record Workout → History → detail → Plan → History, scrolling to the last row, keyboard and sheet dismissal, then start/hide/resume/finish. Verify selection, back stack, state and actual taps on the final row above the floating bar. Only the foreground navigation surface should accept input. Capture the first failing transition before changing native tab behavior. Add a regression for each reproduced failure.

Walk every reachable native screen and sheet, including onboarding, Plan and day editor, template configuration, library search/filters/no matches, history/calendar/day detail, progress, workout variants, settings, sync states, finish and summary. Exercise short and long lists, dark/light appearances, default/largest text, keyboard, VoiceOver labels and focus, and background/resume. Use local fixtures for offline, signed-out and failure states. Inspect the screenshots yourself, including visible text near the tab bar that the existing contrast audit excludes. Reproduce additional defects before changing code.

Return the screen/state inventory, labeled screenshot pairs and navigation recording, exact files/symbols, failing-before and passing-after checks, commands and test counts. Distinguish simulator observations, code findings and unverified cases. Do not invent results. No real accounts, production services, phone installation, commit, push or deployment.

Run the full package and the complete server-independent iOS UI suite on one final working tree, and report retries separately. Run the unsigned Release build.
```
