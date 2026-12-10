# 002 · iPhone workout layout

Reviewed main at 0a8feaa with unstaged GymKit, SwiftUI and test changes. The screenshot baseline is historical. The seven 1242 × 2688 PNGs in build/shots cover Start, active workout, keyboard, routine editor, library, history and calendar. Four earlier XCTest PNG attachments cover light-mode Start, live rows, keyboard and largest-text routine editor. Test logs identify the iPhone 11 Pro Max test destination. Exact source revision for each PNG is unavailable.

Commands included git status --short --branch, git rev-parse --short HEAD, xcrun simctl list devices available, file and sips for the PNGs, and inspection of the test attachment manifests and the current SwiftUI sources. CoreSimulator refused the connection, the shell permission policy rejected elevation, and Simulator was unavailable through the app interface. Fresh simulator screenshots, builds and tests completed in this review: 0. No claim of complete screen coverage.

## Findings open for verification

- P2 usability, routine editor. In the archived AX largest-text capture a single exercise name breaks into six fragments. PlanView.swift lines 142–162 still wrap one HStack inside a VStack. The existing UI test at MyGymUITests.swift:838 checks that plus can be tapped. It does not check the name's available width.
- P2 visual design, logging. WorkoutView.swift lines 235–262, 267–283, 357–359 and 385–393. The default live capture shows large blocks of dark editable controls, a progression explanation, then column headings before each exercise's first set. The 44-point cell surface nearly fills its row. Unfinished ticks already display a checkmark (lines 417–425).
- P2 visual design, start. TodayView.swift lines 53–79 allocate up to eight preview rows ahead of templates. The five-exercise capture has no fully visible template card.
- P3 visual design, history. LogView.swift lines 77–91 give both columns flexible frames. Exercise names truncate even beside short best-set values.
- Calendar capture shows solid marked days. The untrained-day highlight implementation has changed relative to the archived image. Recheck current rendering before prescribing any date-related change. The library's repeated # placeholders in this offline capture follow ExercisesView.ExerciseImage.placeholder. Neither is evidence of broken records or media services.

## Claude handoff

```text
Polish the native myGym iPhone workout flow. Start on the existing working tree and preserve its uncommitted changes. Use the user's Strong screenshots for visual hierarchy and the existing myGym images in build/shots as historical references.

First capture the current app on the “iPhone 11 Pro Max test” simulator using isolated synthetic data. Record runtime, appearance, text size, fixture, and revision including local changes. Keep the same data and scroll position for each before/after pair.

1. Fix the routine editor at the largest Dynamic Type size. In MyGym/PlanView.swift the accessibility branch wraps the existing horizontal row in a VStack. Give the exercise title and subtitle the available width and place the set-count controls below them at accessibility sizes. At standard sizes keep the inline counter, show the set count once, and move repeated progression detail into the existing detail view. Preserve per-routine counts, pyramid handling and editing. Extend testTheRoutineEditorAtTheLargestText to verify the counter is below the name and that both adjustment buttons work. Include a long exercise name.

2. Make the live workout easier to scan in MyGym/WorkoutView.swift. Keep Set, Previous, load, reps and completion aligned. Reduce the visual height of field backgrounds independently of their 44-point hit areas. Tighten the noninteractive column-heading row and the gaps around Add Set. Keep user-authored setup notes visible. Move automatic progression explanations into the existing detail or disclosure. Give open and completed sets distinct shapes or symbols even in grayscale. Preserve inline editing, Previous while typing, warm-ups, specialized set modes, rest controls, swipe actions, VoiceOver and the large-text layout. Compare identical fixtures and report row pitch and the number of fully visible set rows before and after.

3. In MyGym/TodayView.swift replace the long default preview of today's routine with a compact summary and an explicit expand action. Keep one-tap start for today and empty workouts. On the standard-size test phone with a five-exercise routine and two templates, show at least one complete template card above the tab bar without scrolling. Expansion must still expose the entire prescription.

4. In MyGym/LogView.swift give Best Set the width its values need and let Exercise use the remainder. Use an adaptive layout at accessibility sizes. Verify with two long exercise names that share a prefix and with a long localized load value. Preserve access to full workout details.

Capture the other reachable screens and sheets as a visual inventory, including Plan, exercise configuration, library/search/filter, details, calendar/day history, progress, settings, offline sync, active rest, finish confirmation and summary. Include empty and populated states, keyboard open, light and dark mode, and largest text on the changed screens. Use only a local isolated profile. No real pairing, phone installation, commit, push or deployment.

Review the actual screenshots before reporting. Return labeled before/after pairs, exact files and symbols changed, commands and test counts, and any screens or interactions you could not verify. Keep changes outside the four items above limited to confirmed regressions caused by the patch.
```
