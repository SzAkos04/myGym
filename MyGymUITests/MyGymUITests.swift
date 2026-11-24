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

    let open = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-' AND label == 'Not done'"))
    var ticked = 0
    for _ in 0..<200 {
      if el("rest-skip").exists { el("rest-skip").tap() }
      guard open.count > 0 else { break }
      if let b = open.allElementsBoundByIndex.first(where: \.isHittable) { b.tap(); ticked += 1 }
      else { app.swipeUp(velocity: .fast) }
    }
    XCTAssertEqual(open.count, 0, "every set ticked")
    XCTAssertGreaterThan(ticked, 5)

    el("finish").tap()
    let confirm = app.buttons["Finish and save"].firstMatch
    XCTAssertTrue(shows(confirm))
    confirm.tap()
    XCTAssertTrue(shows(el("summary-done"), 5))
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
    app.buttons["Finish and save"].firstMatch.tap()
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
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }
}
