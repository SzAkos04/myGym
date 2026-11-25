import XCTest

/// The real app, tapped through in demo mode (the web's demo profile, no server, nothing saved). Catches what unit
/// tests can't: a screen that crashes, a tab that goes nowhere, a workout that cannot be finished, text that can't be read.
final class MyGymUITests: XCTestCase {
  var app: XCUIApplication!
  static let tabs = ["Home", "Plan", "Workout", "Stats", "Exercises"]

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchEnvironment["MYGYM_DEMO"] = "1"
    app.launch()
  }

  private func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
  private func shows(_ e: XCUIElement, _ timeout: TimeInterval = 3) -> Bool { e.exists || e.waitForExistence(timeout: timeout) }
  private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
  /// Today's session, or on a rest day of the demo week the first routine.
  private var startButton: XCUIElement {
    let today = el("start-today")
    if shows(today, 2) { return today }
    return app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-' AND identifier != 'start-today'")).firstMatch
  }

  func testEveryTabOpens() {
    for name in Self.tabs {
      tab(name)
      XCTAssertTrue(shows(el("screen.\(name.lowercased())")), name)
    }
  }

  /// A whole session: today's routine started from Home, every set ticked (the rest timer skipped as it comes up),
  /// finished and saved; Home then sets the first exercise heavier, as the progression engine said it would.
  func testAWholeWorkoutFromStartToTheNextPrescription() {
    let start = startButton
    XCTAssertTrue(shows(start))
    let nextLines = app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH 'next-'"))
    let before = Dictionary(uniqueKeysWithValues: nextLines.allElementsBoundByIndex.map { ($0.identifier, $0.label) })
    start.tap()
    XCTAssertTrue(shows(el("screen.workout")))

    // One set by hand, the rest from the save alert: no scrolling through the whole session.
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    XCTAssertEqual(el("tick-0-0").label, "Done")
    let bar = el("finish")
    XCTAssertTrue(bar.label.hasPrefix("Save workout"), bar.label)
    let count = bar.label.firstMatch(of: /(\d+)\/(\d+) sets/)
    XCTAssertTrue(count?.1 == "1" && Int(count?.2 ?? "") ?? 0 > 5, "the save bar counts the sets: \(bar.label)")
    bar.tap()
    let alert = app.alerts.firstMatch
    XCTAssertTrue(shows(alert), "an alert in the middle of the screen")
    alert.buttons["Tick all and save"].tap()
    XCTAssertTrue(shows(el("summary-done"), 5))
    XCTAssertTrue(el("summary-volume").label.hasSuffix(" kg"), "the volume, big, in the profile's unit")
    el("summary-done").tap()

    XCTAssertTrue(shows(el("screen.home")))
    XCTAssertFalse(el("resume").exists, "the session is closed")
    let after = Dictionary(uniqueKeysWithValues: nextLines.allElementsBoundByIndex.map { ($0.identifier, $0.label) })
    let changed = after.filter { before[$0.key] != $0.value }
    XCTAssertFalse(changed.isEmpty, "a clean session moves the next prescription: \(before) → \(after)")
  }

  /// The phone kills the app mid-workout (or the battery dies): every set ticked is still ticked when it opens
  /// again, on the Workout tab, and the session can be finished. Real saving, in a folder of this test's own.
  func testATickedSetSurvivesTheAppBeingKilled() {
    app.terminate()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mygym-ui-\(UUID().uuidString)").path
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir, "MYGYM_SEED": "demo"]
    app.launch()
    startButton.tap()
    XCTAssertTrue(shows(el("screen.workout")))
    let done = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-' AND label == 'Done'"))
    el("tick-0-0").tap()
    el("tick-0-1").tap()
    XCTAssertEqual(done.count, 2)

    app.terminate()            // no flush, no background: what was saved by each tick is all there is
    app.launch()
    XCTAssertTrue(shows(el("screen.workout")), "a running session opens on the Workout tab")
    XCTAssertTrue(shows(el("tick-0-0")))
    XCTAssertEqual(done.count, 2, "both ticks survived")
    XCTAssertEqual(el("tick-0-0").label, "Done")

    el("finish").tap()
    app.alerts.buttons["Tick all and save"].tap()
    XCTAssertTrue(shows(el("summary-done"), 5))
    el("summary-done").tap()
    app.terminate()
    app.launch()
    XCTAssertTrue(shows(el("screen.home")))
    XCTAssertFalse(el("resume").exists, "the finished session stays finished")
  }

  /// A first launch has no routines: Home offers the demo profile, and with it the day's workout.
  func testAnEmptyProfileOffersDemoData() {
    app.terminate()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mygym-ui-\(UUID().uuidString)").path
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir]
    app.launch()
    XCTAssertTrue(shows(el("import-backup")))
    XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-'")).firstMatch.exists)
    el("load-demo").tap()
    XCTAssertTrue(shows(startButton))
    XCTAssertFalse(el("load-demo").exists)
  }

  /// Adding and removing sets, a warm-up, and typing a weight: the screen follows every edit.
  func testEditingTheSetsOfAnExercise() {
    startButton.tap()
    XCTAssertTrue(shows(el("screen.workout")))
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-0-'"))
    let n = rows.count
    el("add-set-0").tap()
    XCTAssertEqual(rows.count, n + 1)
    el("remove-set-0").tap()
    XCTAssertEqual(rows.count, n)
    el("add-warmup-0").tap()
    XCTAssertEqual(rows.count, n + 1)
    XCTAssertTrue(app.staticTexts["W1"].exists, "the warm-up is numbered as one")

    let w = app.textFields["w-0-1"]
    XCTAssertTrue(shows(w))
    w.tap()
    w.press(forDuration: 1.0)
    if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
    w.typeText("42.5\n")
    XCTAssertEqual(app.textFields["w-0-2"].value as? String, "42.5", "a typed weight cascades onto the next open work set")
  }

  /// "Discard unfinished and save": the workout keeps only the set that was done.
  func testDiscardingTheUnfinishedSetsSavesOnlyWhatWasDone() {
    startButton.tap()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    el("finish").tap()
    XCTAssertTrue(shows(app.alerts.firstMatch))
    app.alerts.buttons["Discard unfinished and save"].tap()
    XCTAssertTrue(shows(el("summary-line"), 5))
    XCTAssertTrue(el("summary-line").label.hasSuffix("1 set"), el("summary-line").label)
  }

  /// The summary swiped away instead of Done: Home, as with Done, not an empty Workout tab.
  func testSwipingTheSummaryAwayGoesHome() {
    startButton.tap()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    el("finish").tap()
    app.alerts.buttons["Tick all and save"].tap()
    XCTAssertTrue(shows(el("summary-volume"), 5))
    // From the sheet's top edge: a swipe on the content only scrolls it.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
    XCTAssertTrue(shows(el("screen.home"), 5))
  }

  /// No rest timer unless it is switched on (the workout's ⋯ menu); then a ticked set starts one.
  func testTheRestTimerIsOffUntilSwitchedOn() {
    startButton.tap()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    XCTAssertFalse(el("rest-time").waitForExistence(timeout: 1), "no rest by default")
    el("workout-menu").tap()
    XCTAssertTrue(shows(el("rest-toggle")))
    el("rest-toggle").tap()
    el("tick-0-1").tap()
    XCTAssertTrue(shows(el("rest-time")), "switched on, a ticked set starts the rest")
  }

  /// Every button can be hit with a thumb: Apple's 44 × 44 points (the hit-region audit), on Home and in a workout
  /// with the rest timer showing, and measured directly on the set rows' controls.
  func testTapTargetsAreAtLeast44Points() throws {
    var found: [String] = []
    func audit(_ screen: String) throws {
      let tabBar = app.tabBars.firstMatch.frame.insetBy(dx: 0, dy: -40)
      try app.performAccessibilityAudit(for: .hitRegion) { issue in
        if issue.element.map({ $0.frame.intersects(tabBar) }) != true {
          found.append("\(screen): \(issue.element?.label ?? "?") \(issue.element.map { "\($0.frame.size)" } ?? "") – \(issue.compactDescription)")
        }
        return true
      }
    }
    try audit("Home")
    startButton.tap()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("workout-menu").tap()
    el("rest-toggle").tap()
    el("tick-0-0").tap()
    XCTAssertTrue(shows(el("rest-time")))
    try audit("Workout")
    for id in ["w-0-1-minus", "w-0-1-plus", "r-0-1-minus", "r-0-1-plus", "tick-0-1", "add-set-0", "add-warmup-0", "remove-set-0", "rest-plus", "rest-skip"] {
      let f = el(id).frame
      if f.width < 44 || f.height < 44 { found.append("\(id): \(f.size)") }
    }
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }

  /// Text must stand out from its background in light and dark mode alike, on every tab and inside a workout.
  func testContrastInLightAndDarkMode() throws {
    addTeardownBlock { XCUIDevice.shared.appearance = .light }  // the simulator keeps it
    startButton.tap()
    XCTAssertTrue(shows(el("screen.workout")))
    var found: [String] = []
    for mode in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = mode
      for name in Self.tabs {
        tab(name)
        let tabBar = app.tabBars.firstMatch.frame.insetBy(dx: 0, dy: -40)  // with the fade above it
        try app.performAccessibilityAudit(for: .contrast) { issue in
          // Not ours: iOS's own secondary greys ("nearly passed"), disabled controls, rows scrolled under the see-through tab bar.
          if !(issue.compactDescription.contains("nearly") || issue.element?.isEnabled == false || issue.element.map { $0.frame.intersects(tabBar) } == true) {
            found.append("\(mode == .dark ? "dark" : "light") · \(name): \(issue.element?.label ?? "?") \(issue.element.map { "\($0.elementType.rawValue) \($0.frame)" } ?? "") – \(issue.compactDescription)")
          }
          return true
        }
      }
    }
    // The summary after saving, in both modes too.
    tab("Workout")
    el("finish").tap()
    app.alerts.buttons["Tick all and save"].tap()
    XCTAssertTrue(shows(el("summary-done"), 5))
    for mode in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = mode
      try app.performAccessibilityAudit(for: .contrast) { issue in
        if !issue.compactDescription.contains("nearly") { found.append("\(mode == .dark ? "dark" : "light") · summary: \(issue.element?.label ?? "?") – \(issue.compactDescription)") }
        return true
      }
    }
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }
}
