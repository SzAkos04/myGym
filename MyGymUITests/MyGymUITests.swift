import XCTest

/// The real app, tapped through in demo mode (the web's demo profile, no server, nothing saved). Catches what unit
/// tests can't: a screen that crashes, a tab that goes nowhere, a workout that cannot be finished, text that can't be read.
final class MyGymUITests: XCTestCase {
  var app: XCUIApplication!
  /// The tabs and the screen each opens.
  static let tabs = [("Today", "screen.home"), ("Log", "screen.history"), ("Plan", "screen.plan")]

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchEnvironment["MYGYM_DEMO"] = "1"
    app.launch()
  }

  private func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
  private func shows(_ e: XCUIElement, _ timeout: TimeInterval = 3) -> Bool { e.exists || e.waitForExistence(timeout: timeout) }
  private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
  /// Today's session, or on a rest day of the demo week the first routine (which asks first).
  private func startWorkout() {
    let today = el("start-today")
    if shows(today, 2) { today.tap(); return }
    let other = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-' AND identifier != 'start-today'")).firstMatch
    XCTAssertTrue(shows(other))
    other.tap()
    XCTAssertTrue(shows(el("confirm-start")))
    el("confirm-start").tap()
  }
  /// Save from the workout's menu, answering how the open sets go.
  private func save(_ answer: String = "Tick all and save") {
    el("workout-menu").tap()
    XCTAssertTrue(shows(el("finish")))
    el("finish").tap()
    let alert = app.alerts.firstMatch
    XCTAssertTrue(shows(alert), "an alert in the middle of the screen")
    alert.buttons[answer].tap()
  }
  /// What the first screen of a workout shows as its sets ("60×8", "L 10×8 · R 10×8"…).
  private var setLines: [String] {
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'set-'")).allElementsBoundByIndex.prefix(6).map(\.label)
  }

  func testEveryTabOpens() {
    for (name, screen) in Self.tabs {
      tab(name)
      XCTAssertTrue(shows(el(screen)), name)
    }
  }

  /// A whole session: started from Today, a set ticked with the panel's Done, saved with the rest ticked from the save
  /// alert; Today then has no running session, and the same routine started again is set heavier somewhere, as the
  /// progression engine said it would.
  func testAWholeWorkoutFromStartToTheNextPrescription() {
    startWorkout()
    XCTAssertTrue(shows(el("screen.workout")))
    XCTAssertTrue(shows(el("tick-0-0")))
    let before = setLines
    XCTAssertTrue(shows(el("panel-done")))
    el("panel-done").tap()
    XCTAssertEqual(el("tick-0-0").label, "Done", "Done ticks the current set")
    save()
    XCTAssertTrue(shows(el("summary-done"), 5))
    XCTAssertTrue(el("summary-volume").label.hasSuffix(" kg"), "the volume, big, in the profile's unit")
    el("summary-done").tap()

    XCTAssertTrue(shows(el("screen.home")))
    XCTAssertFalse(el("resume").exists, "the session is closed")
    startWorkout()
    XCTAssertTrue(shows(el("tick-0-0")))
    XCTAssertNotEqual(setLines, before, "a clean session moves the next prescription")
  }

  /// The phone kills the app mid-workout (or the battery dies): every set ticked is still ticked when it opens
  /// again, on the Workout tab, and the session can be finished. Real saving, in a folder of this test's own.
  func testATickedSetSurvivesTheAppBeingKilled() {
    app.terminate()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mygym-ui-\(UUID().uuidString)").path
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir, "MYGYM_SEED": "demo"]
    app.launch()
    startWorkout()
    XCTAssertTrue(shows(el("screen.workout")))
    let done = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-' AND label == 'Done'"))
    el("tick-0-0").tap()
    el("tick-0-1").tap()
    XCTAssertEqual(done.count, 2)

    app.terminate()            // no flush, no background: what was saved by each tick is all there is
    app.launch()
    XCTAssertTrue(shows(el("screen.workout")), "a running session opens on the workout page")
    XCTAssertTrue(shows(el("tick-0-0")))
    XCTAssertEqual(done.count, 2, "both ticks survived")
    XCTAssertEqual(el("tick-0-0").label, "Done")

    save()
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
    XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-'")).firstMatch))
    XCTAssertFalse(el("load-demo").exists)
  }

  /// 12. A profile with a past and no routines: the start card (whose demo button would replace that past) is not offered.
  func testAProfileWithHistoryAndNoRoutinesIsNotOfferedTheDemo() {
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": freshDataDir(), "MYGYM_SEED": "history"]
    app.launch()
    XCTAssertTrue(shows(el("no-routines")))
    XCTAssertFalse(el("load-demo").exists)
    XCTAssertFalse(el("import-backup").exists)
    tab("Log")
    XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch), "the history is still there")
  }

  /// 13. Demo mode: the Sync screen has no pairing form at all.
  func testDemoModeHasNoPairing() {
    el("menu-settings").tap()
    el("settings-sync").tap()
    XCTAssertTrue(shows(el("sync-demo")))
    XCTAssertFalse(el("pair-connect").exists)
    XCTAssertFalse(el("pair-address").exists)
  }

  // MARK: sync with a real myGym API (scripts/test.sh starts one on a scratch folder; skipped without it)

  /// The web's side of the sync tests: the scratch server's profile, by its browser cookie.
  struct Web {
    let base: URL, cookie: String
    static var fromEnv: Web? {
      let e = ProcessInfo.processInfo.environment
      guard let u = e["MYGYM_IT_URL"].flatMap(URL.init(string:)), let c = e["MYGYM_IT_COOKIE"] else { return nil }
      return Web(base: u, cookie: c)
    }
    func call(_ method: String, _ path: String, _ body: Any? = nil) throws -> [String: Any] {
      var r = URLRequest(url: base.appendingPathComponent(path))
      r.httpMethod = method
      r.setValue(cookie, forHTTPHeaderField: "Cookie")
      if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
      var out: (Data?, Int) = (nil, 0)
      let done = DispatchSemaphore(value: 0)
      URLSession.shared.dataTask(with: r) { d, resp, _ in out = (d, (resp as? HTTPURLResponse)?.statusCode ?? 0); done.signal() }.resume()
      done.wait()
      guard out.1 == 200, let d = out.0, let o = try JSONSerialization.jsonObject(with: d) as? [String: Any] else {
        throw NSError(domain: "web", code: out.1, userInfo: [NSLocalizedDescriptionKey: "\(method) \(path): \(out.1)"])
      }
      return o
    }
    var state: [String: Any] { get throws { (try call("GET", "/api/data")["state"] as? [String: Any]) ?? [:] } }
    /// A write the way the web makes one: over the revision it read.
    func edit(_ change: (inout [String: Any]) -> Void) throws {
      let got = try call("GET", "/api/data")
      var s = (got["state"] as? [String: Any]) ?? [:]
      change(&s)
      var body: [String: Any] = ["state": s, "baseRev": got["rev"] ?? 0]
      if let wid = s["_wid"] { body["baseWid"] = wid }
      _ = try call("PUT", "/api/data", body)
    }
    func pairCode() throws -> String { try call("POST", "/api/pair/create", [String: Any]())["code"] as! String }
  }

  private func freshDataDir() -> String {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mygym-ui-\(UUID().uuidString)").path
    try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
    return dir
  }

  private func connect(_ web: Web) throws {
    el("pair-address").tap()
    el("pair-address").typeText(web.base.absoluteString)
    el("pair-code").tap()
    el("pair-code").typeText(try web.pairCode())
    el("pair-connect").tap()
  }

  /// A new phone, paired with the code the web hands out: it shows the web's routines, a workout saved on it lands on
  /// the server with everything of the web's kept, and a change made on the web comes down on a pull to refresh.
  func testPairingThenAWorkoutReachesTheServerAndTheWebsChangesComeBack() throws {
    let web = try XCTUnwrap(Web.fromEnv, "scripts/test.sh starts the server")
    try web.edit { s in
      s["unit"] = "kg"
      s["routines"] = [["id": "r-it", "name": "Server Push", "ex": [["id": "0025", "sets": 2, "reps": 5, "weight": 60]]]]
      s["workouts"] = [[String: Any]]()
      s["webOnly"] = ["kept": [1, "two", true]]
    }
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": freshDataDir()]
    app.launch()

    el("connect").tap()
    try connect(web)
    XCTAssertTrue(shows(el("sync-status"), 10), "connected")
    el("sync-done").tap()
    XCTAssertTrue(shows(el("start-r-it"), 5), "the web's routine is on the phone")

    el("start-r-it").tap()
    el("confirm-start").tap()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    save()
    XCTAssertTrue(shows(el("summary-done"), 5))
    el("summary-done").tap()

    var server: [String: Any] = [:]
    for _ in 0..<40 {
      server = try web.state
      if ((server["workouts"] as? [Any]) ?? []).count == 1 { break }
      Thread.sleep(forTimeInterval: 0.25)
    }
    let workouts = (server["workouts"] as? [[String: Any]]) ?? []
    XCTAssertEqual(workouts.count, 1, "the workout reached the server")
    XCTAssertEqual(workouts.first?["name"] as? String, "Server Push")
    XCTAssertEqual((server["webOnly"] as? [String: Any])?["kept"] as? NSArray, [1, "two", true] as NSArray, "the web's own field went back untouched")
    XCTAssertNil(server["active"])
    XCTAssertFalse(el("sync-banner").exists, "nothing waiting")

    // The web renames the routine; a pull to refresh brings it down.
    try web.edit { s in
      var rs = s["routines"] as! [[String: Any]]; rs[0]["name"] = "Renamed On The Web"; s["routines"] = rs
    }
    // Pull to refresh, the way a thumb does it: from near the top, a long way down.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9)))
    XCTAssertTrue(shows(app.staticTexts["Renamed On The Web"], 10), "a pull to refresh syncs")
    XCTAssertTrue(el("server-status").label.hasPrefix("Synced") || el("server-status").label.hasPrefix("Connected"), el("server-status").label)

    // Trained on the web meanwhile: the app comes back from the background with it, nothing tapped.
    try web.edit { s in
      var rs = s["routines"] as! [[String: Any]]; rs[0]["name"] = "Back From The Web"; s["routines"] = rs
    }
    XCUIDevice.shared.press(.home)
    app.activate()
    XCTAssertTrue(shows(app.staticTexts["Back From The Web"], 10), "an open syncs")
  }

  /// A phone with workouts of its own (here the demo's) is asked before anything is uploaded; "Leave them out" uploads
  /// nothing and the phone shows the server's profile.
  func testAFirstPairingAsksBeforeUploadingThePhonesWorkouts() throws {
    let web = try XCTUnwrap(Web.fromEnv, "scripts/test.sh starts the server")
    try web.edit { s in
      s["routines"] = [["id": "r-only-server", "name": "Only On Server", "ex": [[String: Any]]()]]
      s["workouts"] = [[String: Any]]()
    }
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": freshDataDir(), "MYGYM_SEED": "demo"]
    app.launch()
    el("menu-settings").tap()
    el("settings-sync").tap()
    try connect(web)
    let alert = app.alerts.firstMatch
    XCTAssertTrue(shows(alert, 10))
    XCTAssertTrue(alert.label.contains("workouts the server does not"), alert.label)
    alert.buttons["Leave them out"].tap()
    XCTAssertTrue(shows(el("sync-status"), 10))
    el("sync-done").tap()
    XCTAssertTrue(shows(el("start-r-only-server"), 5), "the server's profile")
    XCTAssertEqual(((try web.state["workouts"] as? [Any]) ?? []).count, 0, "nothing was uploaded")
  }

  /// 2. Killed while the first pairing's question is up: the phone's data is all there, nothing is paired, and the
  /// question comes again with a new code; then "Upload them" uploads.
  func testARestartBeforeTheFirstPairingIsAnsweredKeepsThePhonesData() throws {
    let web = try XCTUnwrap(Web.fromEnv, "scripts/test.sh starts the server")
    try web.edit { s in
      s["routines"] = [["id": "r-only-server", "name": "Only On Server", "ex": [[String: Any]]()]]
      s["workouts"] = [[String: Any]]()
    }
    let dir = freshDataDir()
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir, "MYGYM_SEED": "demo"]
    app.launch()
    el("menu-settings").tap()
    el("settings-sync").tap()
    try connect(web)
    XCTAssertTrue(shows(app.alerts.firstMatch, 10))
    app.terminate()                                      // no answer
    app.launch()
    XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-'")).firstMatch), "the phone's own routines are still there")
    XCTAssertFalse(el("start-r-only-server").exists, "nothing of the server's was taken")
    el("menu-settings").tap()
    XCTAssertTrue(shows(el("settings-sync")))
    XCTAssertTrue(el("settings-sync").label.hasPrefix("Connect to your server"), "not paired: \(el("settings-sync").label)")
    el("settings-sync").tap()
    try connect(web)
    let alert = app.alerts.firstMatch
    XCTAssertTrue(shows(alert, 10), "asked again")
    alert.buttons["Upload them"].tap()
    XCTAssertTrue(shows(el("sync-status"), 10))
    var n = 0
    for _ in 0..<40 { n = ((try web.state["workouts"] as? [Any]) ?? []).count; if n > 0 { break }; Thread.sleep(forTimeInterval: 0.25) }
    XCTAssertGreaterThan(n, 0, "uploaded once asked")
  }

  // MARK: the other screens

  /// Exercises (from Plan): a search finds the bench press, its page shows your best and your sessions.
  func testExercisesSearchAndAnExercisesPage() {
    tab("Plan")
    let open = el("open-exercises")
    for _ in 0..<4 where !open.isHittable { app.swipeUp() }
    open.tap()
    XCTAssertTrue(shows(el("screen.exercises")))
    let search = app.searchFields.firstMatch
    XCTAssertTrue(shows(search))
    search.tap()
    search.typeText("barbell bench")
    let bench = el("exercise-0025")
    XCTAssertTrue(shows(bench))
    bench.tap()
    XCTAssertTrue(shows(el("exercise-detail")))
    XCTAssertTrue(shows(app.staticTexts["Your best"]))
    XCTAssertTrue(app.staticTexts["Estimated 1RM"].exists)
  }

  /// The log: a workout's page, and deleting it takes it out of the list.
  func testHistoryAWorkoutsPageAndDeletingIt() {
    tab("Log")
    let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch
    XCTAssertTrue(shows(first))
    let id = first.identifier
    first.tap()
    XCTAssertTrue(shows(el("delete-workout")))
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '×'")).count > 0, "its sets, as the web writes them")
    el("delete-workout").tap()
    app.alerts.buttons["Delete"].tap()
    XCTAssertTrue(shows(el("screen.history")))
    XCTAssertFalse(el(id).waitForExistence(timeout: 1), "gone from the log")
  }

  /// A weigh-in: typed, saved, and the latest shows it.
  func testAWeighIn() {
    tab("Log")
    el("open-bodyweight").tap()
    XCTAssertTrue(shows(el("log-weighin")))
    el("log-weighin").tap()
    let field = app.textFields["weighin"]
    XCTAssertTrue(shows(field))
    field.tap()
    field.press(forDuration: 1.0)
    if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
    field.typeText("79.4")
    let typed = field.value as? String ?? "?"
    el("weighin-save").tap()           // straight from the field: no return, no tap elsewhere first
    XCTAssertTrue(shows(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '79.4 kg'")).firstMatch),
                  "DIAG typed \(typed); kg texts: \(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'kg'")).allElementsBoundByIndex.map(\.label))")
  }

  /// Plan: a routine put on a rest day, a new routine with an exercise from the catalogue, its sets changed.
  func testPlanTheWeekAndANewRoutine() {
    tab("Plan")
    XCTAssertTrue(shows(el("screen.plan")))
    let tuesday = el("day-2")
    XCTAssertTrue(tuesday.label.contains("Rest"), tuesday.label)
    tuesday.tap()
    let routine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-routine-'")).firstMatch
    XCTAssertTrue(shows(routine))
    let name = routine.label
    routine.tap()
    el("day-done").tap()
    XCTAssertFalse(el("day-2").label.contains("Rest"), "Tuesday holds \(name) now: \(el("day-2").label)")

    el("new-routine").tap()
    app.alerts.textFields.firstMatch.typeText("Arms")
    app.alerts.buttons["Create"].tap()
    XCTAssertTrue(shows(el("routine-editor")), "a new routine opens in the editor")
    XCTAssertEqual(app.textFields["routine-name"].value as? String, "Arms")
    el("add-exercise").tap()
    let search = app.searchFields.firstMatch
    XCTAssertTrue(shows(search))
    search.tap()
    search.typeText("barbell curl")
    let curl = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pick-'")).firstMatch
    XCTAssertTrue(shows(curl))
    curl.tap()
    XCTAssertTrue(shows(el("routine-ex-0")))
    el("routine-ex-0").tap()
    XCTAssertTrue(shows(el("cfg-sets-plus")))
    el("cfg-sets-plus").tap()
    el("config-done").tap()
    XCTAssertTrue(el("routine-ex-0").label.contains("4 ×"), el("routine-ex-0").label)
    el("routine-save").tap()
    app.navigationBars.buttons.firstMatch.tap()
    let arms = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-' AND label CONTAINS 'Arms'")).firstMatch
    for _ in 0..<6 where !arms.exists { app.swipeUp() }
    XCTAssertTrue(shows(arms))
    XCTAssertTrue(arms.label.contains("1 exercises"), arms.label)
  }

  /// Settings: the default rest, stepped, stays.
  func testSettingsTheDefaultRest() {
    el("menu-settings").tap()
    let rest = app.textFields["rest-default"]
    XCTAssertTrue(shows(rest))
    let before = Double(rest.value as? String ?? "") ?? 0
    el("rest-default-plus").tap()
    XCTAssertEqual(Double(app.textFields["rest-default"].value as? String ?? ""), before + 15)
    el("settings-done").tap()
    el("menu-settings").tap()
    XCTAssertEqual(Double(app.textFields["rest-default"].value as? String ?? ""), before + 15)
  }

  /// Every control on every screen and sheet can be hit with a thumb: Apple's 44 × 44 points (the hit-region audit).
  func testEveryScreenHas44PointTargets() throws {
    var found: [String] = []
    func audit(_ screen: String) throws {
      let tabBar = app.tabBars.firstMatch.frame.insetBy(dx: 0, dy: -40)
      try app.performAccessibilityAudit(for: .hitRegion) { issue in
        // An issue with no element is a node iOS keeps to itself (the pushed search screen has one, nowhere in the
        // element tree): nothing of this app's to resize.
        if let e = issue.element, !e.frame.intersects(tabBar) {
          found.append("\(screen): \(issue.element?.label ?? "?") \(issue.element.map { "type \($0.elementType.rawValue) id '\($0.identifier)' \($0.frame)" } ?? "") – \(issue.compactDescription) – \(issue.detailedDescription)")
        }
        return true
      }
    }
    tab("Plan"); try audit("Plan")
    el("day-1").tap(); XCTAssertTrue(shows(el("day-done"))); try audit("Plan day"); el("day-done").tap()
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-'")).firstMatch.tap()
    XCTAssertTrue(shows(el("routine-ex-0"))); try audit("Routine")
    el("routine-ex-0").tap(); XCTAssertTrue(shows(el("config-done"))); try audit("Exercise settings")
    app.buttons["Cancel"].firstMatch.tap()
    app.navigationBars.buttons.firstMatch.tap()
    let open = el("open-exercises")
    for _ in 0..<4 where !open.isHittable { app.swipeUp() }
    open.tap(); XCTAssertTrue(shows(el("screen.exercises"))); try audit("Exercises")
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-'")).firstMatch.tap()
    // A long page flashes iOS's own scroll bar as it opens: a grab handle 30 points wide, not a control of this app.
    // The audit runs once it has faded.
    XCTAssertTrue(shows(el("exercise-detail"))); Thread.sleep(forTimeInterval: 2); try audit("Exercise page")
    tab("Log"); try audit("Log")
    el("open-bodyweight").tap(); XCTAssertTrue(shows(el("log-weighin"))); try audit("Body weight")
    app.navigationBars.buttons.firstMatch.tap()
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch.tap()
    XCTAssertTrue(shows(el("delete-workout"))); try audit("Workout page")
    tab("Today"); el("menu-settings").tap()
    XCTAssertTrue(shows(el("settings-done"))); try audit("Settings")
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }

  /// Adding a set and a warm-up (from the exercise's page), deleting one with a swipe, and typing a weight into the
  /// panel for a picked set: the log follows every edit.
  func testEditingTheSetsOfAnExercise() {
    startWorkout()
    XCTAssertTrue(shows(el("screen.workout")))
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-0-'"))
    XCTAssertTrue(shows(rows.firstMatch))
    let n = rows.count
    let page = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-'")).firstMatch
    page.tap()
    XCTAssertTrue(shows(el("add-set-0")))
    el("add-set-0").tap()
    el("add-warmup-0").tap()
    el("exercise-done").tap()
    XCTAssertEqual(rows.count, n + 2)
    XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'W1,'")).firstMatch.exists, "the warm-up is numbered as one")
    el("set-0-\(n + 1)").swipeLeft()
    el("delete-set-0-\(n + 1)").tap()
    XCTAssertEqual(rows.count, n + 1)

    el("set-0-1").tap()                 // the first work set (after the warm-up) is now the panel's
    let w = app.textFields["w-0-1"]
    XCTAssertTrue(shows(w))
    w.tap()
    w.press(forDuration: 1.0)
    if app.menuItems["Select All"].waitForExistence(timeout: 2) { app.menuItems["Select All"].tap() }
    w.typeText("42.5\n")
    el("set-0-2").tap()
    XCTAssertEqual(app.textFields["w-0-2"].value as? String, "42.5", "a typed weight cascades onto the next open work set")
  }

  /// "Discard unfinished and save": the workout keeps only the set that was done.
  func testDiscardingTheUnfinishedSetsSavesOnlyWhatWasDone() {
    startWorkout()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    save("Discard unfinished and save")
    XCTAssertTrue(shows(el("summary-line"), 5))
    XCTAssertTrue(el("summary-line").label.hasSuffix("1 set"), el("summary-line").label)
  }

  /// The summary swiped away instead of Done: Today, as with Done, not an empty workout page.
  func testSwipingTheSummaryAwayGoesHome() {
    startWorkout()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    save()
    XCTAssertTrue(shows(el("summary-volume"), 5))
    // From the sheet's top edge: a swipe on the content only scrolls it.
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
    XCTAssertTrue(shows(el("screen.home"), 5))
  }

  /// No rest timer unless it is switched on (the workout's More menu); then a ticked set starts one.
  func testTheRestTimerIsOffUntilSwitchedOn() {
    startWorkout()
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
    try audit("Today")
    startWorkout()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("workout-menu").tap()
    el("rest-toggle").tap()
    el("tick-0-0").tap()
    XCTAssertTrue(shows(el("rest-time")))
    try audit("Workout")
    for id in ["w-0-1-minus", "w-0-1-plus", "r-0-1-minus", "r-0-1-plus", "tick-0-1", "panel-done", "rest-plus", "rest-skip"] {
      let f = el(id).frame
      if f.width < 44 || f.height < 44 { found.append("\(id): \(f.size)") }
    }
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }

  /// Text must stand out from its background in light and dark mode alike, on every tab, inside a workout and on the
  /// summary after saving.
  func testContrastInLightAndDarkMode() throws {
    addTeardownBlock { XCUIDevice.shared.appearance = .light }  // the simulator keeps it
    startWorkout()
    XCTAssertTrue(shows(el("screen.workout")))
    var found: [String] = []
    func audit(_ name: String, _ mode: XCUIDevice.Appearance) throws {
      let tabBar = app.tabBars.firstMatch.exists ? app.tabBars.firstMatch.frame.insetBy(dx: 0, dy: -40) : .zero  // with the fade above it
      let panel = el("panel").exists ? el("panel").frame : .zero
      let panelOwn = Set(el("panel").exists ? el("panel").descendants(matching: .any).allElementsBoundByIndex.map { "\($0.frame)" } : [])
      let navBar = app.navigationBars.firstMatch.exists ? app.navigationBars.firstMatch.frame : .zero
      try app.performAccessibilityAudit(for: .contrast) { issue in
        // Not ours: iOS's own secondary greys ("nearly passed"), disabled controls, the navigation bar's glass buttons
        // (iOS draws them; the audit reads the glass, not the word), rows scrolled under the see-through tab bar or
        // under the workout's panel and its fade (the panel's own text is still checked).
        let fade = panel.insetBy(dx: 0, dy: -40)
        let under = issue.element.map { e in
          e.frame.intersects(tabBar) || navBar.contains(e.frame) || (e.frame.intersects(fade) && !panelOwn.contains("\(e.frame)"))
        } == true
        if !(issue.compactDescription.contains("nearly") || issue.element?.isEnabled == false || under) {
          found.append("\(mode == .dark ? "dark" : "light") · \(name): \(issue.element?.label ?? "?") \(issue.element.map { "\($0.elementType.rawValue) \($0.frame)" } ?? "") – \(issue.compactDescription)")
        }
        return true
      }
    }
    for mode in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = mode
      try audit("Workout", mode)
    }
    el("hide-workout").tap()
    for mode in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = mode
      for (name, _) in Self.tabs { tab(name); try audit(name, mode) }
    }
    tab("Today")
    el("resume").tap()
    save()
    XCTAssertTrue(shows(el("summary-done"), 5))
    for mode in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = mode
      try audit("summary", mode)
    }
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }
}
