import XCTest

/// The real app, tapped through in demo mode (the web's demo profile, no server, nothing saved). Catches what unit
/// tests can't: a screen that crashes, a tab that goes nowhere, a workout that cannot be finished, text that can't be read.
final class MyGymUITests: XCTestCase {
  var app: XCUIApplication!
  /// The tabs and the screen each opens.
  static let tabs = [("History", "screen.history"), ("Workout", "screen.home"), ("Plan", "screen.plan")]

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchEnvironment["MYGYM_DEMO"] = "1"
    // The numbers these tests read ("62.5") whatever the simulator's region; the decimal-comma test sets its own.
    app.launchArguments = ["-AppleLocale", "en_US"]
    app.launch()
  }
  /// Types into a search field once it has the keyboard (a tap while a sheet is still sliding in is lost).
  private func search(_ text: String) {
    let f = app.searchFields.firstMatch
    XCTAssertTrue(shows(f))
    f.tap()
    if !app.keyboards.firstMatch.waitForExistence(timeout: 2) { f.tap() }
    f.typeText(text)
  }

  private func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
  private func shows(_ e: XCUIElement, _ timeout: TimeInterval = 3) -> Bool { e.exists || e.waitForExistence(timeout: timeout) }
  private func el(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
  /// Today's session, or on a rest day of the demo week the first routine (which asks first).
  private func startWorkout() {
    let today = el("start-today")
    if shows(today, 2) { today.tap(); return }
    let other = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-' AND identifier != 'start-today'")).firstMatch
    for _ in 0..<8 where !(other.exists && other.isHittable) { app.swipeUp() }   // the templates sit under Quick Start
    XCTAssertTrue(shows(other))
    other.tap()
    XCTAssertTrue(shows(el("confirm-start")))
    el("confirm-start").tap()
  }
  /// Finish from the toolbar, answering how the open sets go.
  private func save(_ answer: String = "Tick all and save") {
    XCTAssertTrue(shows(el("finish")))
    el("finish").tap()
    let alert = app.alerts.firstMatch
    XCTAssertTrue(shows(alert), "an alert in the middle of the screen")
    alert.buttons[answer].tap()
  }
  /// What the first screen of a workout holds as today's numbers: the weight and reps typed in the rows.
  private var setLines: [String] {
    app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'w-' OR identifier BEGINSWITH 'r-'")).allElementsBoundByIndex
      .prefix(12).map { ($0.value as? String) ?? "" }
  }
  private func isDone(_ id: String) -> Bool { el(id).value as? String == "Done" }

  func testEveryTabOpens() {
    for (name, screen) in Self.tabs {
      tab(name)
      XCTAssertTrue(shows(el(screen)), name)
    }
  }

  /// A whole session: started from Workout, a set ticked in its row, saved with the rest ticked from the save
  /// alert; Today then has no running session, and the same routine started again is set heavier somewhere, as the
  /// progression engine said it would.
  func testAWholeWorkoutFromStartToTheNextPrescription() {
    startWorkout()
    XCTAssertTrue(shows(el("screen.workout")))
    XCTAssertTrue(shows(el("tick-0-0")))
    let before = setLines
    XCTAssertFalse(before.isEmpty, "weight and reps sit in the rows")
    el("tick-0-0").tap()
    XCTAssertTrue(isDone("tick-0-0"), "the row's tick ticks that set")
    XCTAssertFalse(el("panel").exists, "no panel for an ordinary set")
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
    let done = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-' AND value == 'Done'"))
    el("tick-0-0").tap()
    el("tick-0-1").tap()
    XCTAssertEqual(done.count, 2)

    app.terminate()            // no flush, no background: what was saved by each tick is all there is
    app.launch()
    XCTAssertTrue(shows(el("screen.workout")), "a running session opens on the workout page")
    XCTAssertTrue(shows(el("tick-0-0")))
    XCTAssertEqual(done.count, 2, "both ticks survived")
    XCTAssertTrue(isDone("tick-0-0"))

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
    tab("History")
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
    tab("History")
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

  /// The Log tab is workouts and progress only: no body weight, no weigh-in anywhere; a workout's page opens from it.
  func testLogShowsWorkoutsAndProgressWithNoWeighIn() {
    tab("History")
    XCTAssertTrue(shows(el("open-progress")))
    XCTAssertFalse(el("open-bodyweight").exists)
    XCTAssertFalse(app.staticTexts["Body weight"].exists)
    el("open-progress").tap()
    XCTAssertTrue(shows(app.navigationBars["Progress"]))
    app.navigationBars.buttons.firstMatch.tap()
    let first = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch
    XCTAssertTrue(shows(first))
    first.tap()
    XCTAssertTrue(shows(el("delete-workout")), "a workout's page")
    XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'weigh'")).firstMatch.exists)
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
    tab("History"); try audit("History")
    el("open-calendar").tap(); XCTAssertTrue(shows(el("screen.calendar"))); try audit("Calendar"); el("calendar-close").tap()
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch.tap()
    XCTAssertTrue(shows(el("delete-workout"))); try audit("Workout page")
    tab("Workout"); try audit("Start Workout"); el("menu-settings").tap()
    XCTAssertTrue(shows(el("settings-done"))); try audit("Settings")
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }

  /// Adding a set (the row under the exercise) and a warm-up (its ⋯ menu), deleting one with a swipe, and typing a
  /// weight straight into a row: the next open work set follows it.
  func testEditingTheSetsOfAnExercise() {
    startWorkout()
    XCTAssertTrue(shows(el("screen.workout")))
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-0-'"))
    XCTAssertTrue(shows(rows.firstMatch))
    let n = rows.count
    el("add-set-0").tap()
    let menu = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-menu-'")).firstMatch
    menu.tap()
    XCTAssertTrue(shows(app.buttons["Add a warm-up set"]))
    app.buttons["Add a warm-up set"].tap()
    XCTAssertEqual(rows.count, n + 2)
    XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Warm-up 1,'")).firstMatch.exists, "the warm-up is numbered as one")
    el("set-0-\(n + 1)").swipeLeft()
    el("delete-set-0-\(n + 1)").tap()
    XCTAssertEqual(rows.count, n + 1)

    cell("w-0-1", "42.5")              // the first work set, after the warm-up: no tap on the row first
    el("keyboard-done").tap()
    XCTAssertEqual(app.textFields["w-0-1"].value as? String, "42.5")
    XCTAssertEqual(app.textFields["w-0-2"].value as? String, "42.5", "a typed weight cascades onto the next open work set")
  }

  /// A Hungarian phone types a decimal comma: 17,5 is 17.5 kg, and the row writes it back with the comma.
  func testADecimalCommaIsAWeight() {
    app.terminate()
    app.launchArguments = ["-AppleLocale", "hu_HU", "-AppleLanguages", "(en)"]
    app.launch()
    startWorkout()
    XCTAssertTrue(shows(app.textFields["w-0-0"]))
    cell("w-0-0", "17,5")
    el("keyboard-done").tap()
    XCTAssertEqual(app.textFields["w-0-0"].value as? String, "17,5")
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

  /// No rest timer unless it is switched on (the toolbar's timer menu); then a ticked set starts one.
  func testTheRestTimerIsOffUntilSwitchedOn() {
    startWorkout()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    XCTAssertFalse(el("rest-time").waitForExistence(timeout: 1), "no rest by default")
    el("rest-menu").tap()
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
    try audit("Start Workout")
    startWorkout()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("rest-menu").tap()
    el("rest-toggle").tap()
    el("tick-0-0").tap()
    XCTAssertTrue(shows(el("rest-time")))
    try audit("Workout")
    // The toolbar's own items (Hide, the timer, Finish) are sized by iOS: the audit above checks their hit regions.
    for id in ["w-0-1", "r-0-1", "tick-0-1", "add-set-0", "rest-plus", "rest-skip"] {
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
    tab("Workout")
    el("resume").tap()
    save()
    XCTAssertTrue(shows(el("summary-done"), 5))
    for mode in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = mode
      try audit("summary", mode)
    }
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }

  // MARK: the Strong-style flow

  /// Types into a row's cell: a tap empties it (the old number stays as the hint), the typing replaces it.
  private func cell(_ id: String, _ text: String) {
    let f = app.textFields[id]
    XCTAssertTrue(shows(f), id)
    for _ in 0..<4 where !f.isHittable { app.swipeUp() }
    f.tap()
    f.typeText(text)
  }
  private func setLabel(_ i: Int) -> String { el("set-0-\(i)").label }
  private func sets(_ n: Int) -> String { n == 1 ? "1 set" : "\(n) sets" }

  /// A routine made from nothing: named, bench press added (straight back to the routine, no settings), its working
  /// sets stepped beside it, saved. `warmups`: a warm-up set asked of the routine (its exercise settings).
  private func makeRoutine(_ name: String, sets want: Int, warmups: Int = 0) {
    tab("Plan")
    el("new-routine").tap()
    app.alerts.textFields.firstMatch.typeText(name)
    let create = app.alerts.buttons["Create"]
    create.tap()
    if !shows(el("routine-editor")) && create.exists { create.tap() }   // a tap during the alert's own animation is lost
    XCTAssertTrue(shows(el("routine-editor")))
    el("add-exercise").tap()
    search("barbell bench press")
    XCTAssertTrue(shows(el("pick-0025")))
    el("pick-0025").tap()
    XCTAssertTrue(shows(el("routine-sets-0")), "back in the routine, the count beside the exercise")
    XCTAssertFalse(el("config-done").exists, "no exercise settings on the way")
    for _ in 0..<20 where el("routine-sets-0").label != sets(want) {
      let now = Int(el("routine-sets-0").label.split(separator: " ").first ?? "0") ?? 0
      el(now < want ? "routine-sets-0-plus" : "routine-sets-0-minus").tap()
    }
    XCTAssertEqual(el("routine-sets-0").label, sets(want))
    if warmups > 0 {
      el("routine-ex-0").tap()
      XCTAssertTrue(shows(el("cfg-warmupSets-plus")))
      for _ in 0..<warmups { el("cfg-warmupSets-plus").tap() }
      el("config-done").tap()
      XCTAssertEqual(el("routine-sets-0").label, sets(want), "warm-ups are not working sets")
    }
    el("routine-save").tap()
    app.navigationBars.buttons.firstMatch.tap()
  }
  private func startRoutine(_ name: String) {
    tab("Workout")
    let b = app.buttons.matching(NSPredicate(format: "label == %@", "Start \(name)")).firstMatch
    for _ in 0..<4 where !(b.exists && b.isHittable) { app.swipeUp() }
    XCTAssertTrue(shows(b), "Start \(name)")
    b.tap()
    XCTAssertTrue(shows(el("confirm-start")))
    el("confirm-start").tap()
    XCTAssertTrue(shows(el("screen.workout")))
  }
  private func routineSets(_ name: String) -> String {
    tab("Plan")
    let r = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-' AND label BEGINSWITH %@", name)).firstMatch
    XCTAssertTrue(shows(r), name)
    r.tap()
    XCTAssertTrue(shows(el("routine-sets-0")))
    let label = el("routine-sets-0").label
    app.navigationBars.buttons.firstMatch.tap()
    return label
  }
  private func shot(_ name: String) {
    let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    a.name = name; a.lifetime = .keepAlways
    add(a)
  }
  private var ticks: XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-0-'")) }

  /// The acceptance case, in a profile of its own (no server: offline). Routines A (3 bench sets) and B (5), each with a
  /// warm-up. B's older session; then A's newer one: 0 kg × 6 warm-up, 60×8, 62.5×6, 62.5×5. B started again shows,
  /// with no tap, the warm-up's reference, A's three work sets and two dashes; 65×5 typed and ticked on the second
  /// work row leaves its Previous alone, with the keyboard open, after a sixth set, and through a relaunch; both
  /// routines keep their counts.
  func testPreviousBesideEachSetAndCountsPerRoutine() {
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": freshDataDir()]
    app.launch()
    makeRoutine("Routine A", sets: 3, warmups: 1)
    makeRoutine("Routine B", sets: 5, warmups: 1)
    tab("Workout")
    XCTAssertTrue(shows(el("screen.home")))
    shot("Start Workout")

    startRoutine("Routine B")
    XCTAssertEqual(ticks.count, 6, "a warm-up and five work rows")
    XCTAssertTrue(setLabel(0).hasPrefix("Warm-up 1, previous none"), "a first-ever exercise: \(setLabel(0))")
    XCTAssertTrue(setLabel(1).hasPrefix("Set 1, previous none"), setLabel(1))
    el("tick-0-1").tap()
    save("Discard unfinished and save")
    XCTAssertTrue(shows(el("summary-done"), 5))
    el("summary-done").tap()

    startRoutine("Routine A")
    XCTAssertEqual(ticks.count, 4, "a warm-up and three work rows")
    for (i, (w, r)) in [("0", "6"), ("60", "8"), ("62.5", "6"), ("62.5", "5")].enumerated() {
      cell("w-0-\(i)", w)
      cell("r-0-\(i)", r)
      el("keyboard-done").tap()
      el("tick-0-\(i)").tap()
      XCTAssertTrue(isDone("tick-0-\(i)"))
    }
    save("Save")
    XCTAssertTrue(shows(el("summary-done"), 5))
    el("summary-done").tap()

    startRoutine("Routine B")
    XCTAssertEqual(ticks.count, 6)
    let want = ["Warm-up 1, previous 0 kg × 6 (W)", "Set 1, previous 60 kg × 8", "Set 2, previous 62.5 kg × 6",
                "Set 3, previous 62.5 kg × 5", "Set 4, previous none", "Set 5, previous none"]
    for (i, p) in want.enumerated() { XCTAssertEqual(setLabel(i), p, "row \(i)") }
    XCTAssertTrue(app.staticTexts["0 kg × 6 (W)"].exists && app.staticTexts["62.5 kg × 6"].exists, "on screen, not only read out")
    shot("live workout, Previous column")

    cell("w-0-2", "65")
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
    let kb = app.keyboards.firstMatch.frame
    XCTAssertLessThanOrEqual(app.textFields["w-0-2"].frame.maxY, kb.minY, "the row being typed in stays above the keyboard")
    XCTAssertLessThanOrEqual(el("set-0-2").frame.maxY, kb.minY, "and its Previous with it")
    XCTAssertEqual(setLabel(2), "Set 2, previous 62.5 kg × 6", "while typing")
    shot("live workout, keyboard open")
    cell("r-0-2", "5")
    el("keyboard-done").tap()
    el("tick-0-2").tap()
    XCTAssertTrue(isDone("tick-0-2"))
    XCTAssertEqual(setLabel(2), "Set 2, previous 62.5 kg × 6", "after the tick")
    el("add-set-0").tap()
    XCTAssertEqual(ticks.count, 7, "a sixth work set, today only")
    XCTAssertEqual(setLabel(2), "Set 2, previous 62.5 kg × 6", "after adding a set")

    app.terminate()
    app.launch()
    XCTAssertTrue(shows(el("screen.workout")), "the session resumes")
    XCTAssertTrue(shows(app.textFields["w-0-2"]))
    XCTAssertEqual(app.textFields["w-0-2"].value as? String, "65")
    XCTAssertEqual(app.textFields["r-0-2"].value as? String, "5")
    XCTAssertTrue(isDone("tick-0-2"))
    XCTAssertEqual(setLabel(2), "Set 2, previous 62.5 kg × 6", "after relaunch")
    XCTAssertEqual(ticks.count, 7)
    el("hide-workout").tap()
    XCTAssertEqual(routineSets("Routine A"), "3 sets")
    XCTAssertEqual(routineSets("Routine B"), "5 sets")
  }

  /// An empty workout: Start an Empty Workout opens the exercise picker at once; bench press picked comes with its
  /// rows. Done twice in a day: History has both under the month, and the calendar's day opens both.
  func testEmptyWorkoutsTwiceInADayInHistoryAndTheCalendar() {
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": freshDataDir(), "MYGYM_SEED": "history"]
    app.launch()
    for _ in 0..<2 {
      tab("Workout")
      XCTAssertTrue(shows(el("quick-start")))
      el("quick-start").tap()
      XCTAssertTrue(shows(app.searchFields.firstMatch), "the picker opens by itself")
      search("barbell bench press")
      XCTAssertTrue(shows(el("pick-0025")))
      el("pick-0025").tap()
      XCTAssertTrue(shows(el("tick-0-0")), "the first exercise, with its rows")
      el("tick-0-0").tap()
      el("finish").tap()
      let alert = app.alerts.firstMatch
      XCTAssertTrue(shows(alert))
      // One set (the profile's last bench session had one) is all done: plain Save; more: the open ones left out.
      (alert.buttons["Discard unfinished and save"].exists ? alert.buttons["Discard unfinished and save"] : alert.buttons["Save"]).tap()
      XCTAssertTrue(shows(el("summary-done"), 5))
      el("summary-done").tap()
      XCTAssertTrue(shows(el("screen.home"), 5))
    }
    tab("History")
    XCTAssertTrue(shows(el("open-calendar")))
    let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch
    XCTAssertTrue(card.label.contains("Best Set"), "a card's exercise table: \(card.label)")
    shot("History")
    el("open-calendar").tap()
    XCTAssertTrue(shows(el("screen.calendar")))
    let today = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
    let day = el("day-\(today)")
    XCTAssertTrue(shows(day), "today is marked")
    shot("Calendar")
    day.tap()
    XCTAssertTrue(shows(el("screen.day")))
    XCTAssertEqual(el("screen.day").buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).count, 2, "both of the day's workouts")
    el("calendar-close").tap()
    XCTAssertTrue(shows(el("screen.history")))
  }

  /// The set rows at the largest accessibility text size, with the keyboard up: still tappable, Previous read out,
  /// the row typed in above the keyboard.
  func testTheWorkoutAtTheLargestTextWithTheKeyboard() {
    app.terminate()
    app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch()
    startWorkout()
    XCTAssertTrue(shows(el("tick-0-0")))
    for _ in 0..<6 where !el("tick-0-0").isHittable { app.swipeUp() }
    XCTAssertTrue(el("tick-0-0").isHittable)
    XCTAssertTrue(setLabel(0).contains("previous "), setLabel(0))
    shot("largest text")
    cell("w-0-0", "5")
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
    XCTAssertLessThanOrEqual(app.textFields["w-0-0"].frame.maxY, app.keyboards.firstMatch.frame.minY, "above the keyboard")
    shot("largest text, keyboard open")
  }

  /// Exercises: a big title, search in view, the two filters, A to Z under letters.
  func testTheExerciseLibrary() {
    tab("Plan")
    let open = el("open-exercises")
    for _ in 0..<4 where !open.isHittable { app.swipeUp() }
    open.tap()
    XCTAssertTrue(shows(el("screen.exercises")))
    XCTAssertTrue(app.searchFields.firstMatch.exists)
    let any = { (l: String) in self.app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", l)).firstMatch }
    XCTAssertTrue(shows(any("Any Body Part")) && any("Any Category").exists, app.debugDescription)
    XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-'")).firstMatch.exists, "the list, A to Z")
    shot("Exercises")
    any("Any Body Part").tap()
    XCTAssertTrue(shows(app.buttons["Chest"]))
    app.buttons["Chest"].tap()
    XCTAssertTrue(shows(any("Chest")), "the filter shows its value")
    XCTAssertTrue(app.staticTexts["A"].exists || app.staticTexts["B"].exists)
  }

  /// The routine editor at the largest text: the count and its buttons still there and tappable.
  func testTheRoutineEditorAtTheLargestText() {
    app.terminate()
    app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch()
    tab("Plan")
    let r = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-'")).firstMatch
    for _ in 0..<12 where !(r.exists && r.isHittable) { app.swipeUp() }   // the routines sit under the week
    XCTAssertTrue(shows(r))
    r.tap()
    XCTAssertTrue(shows(el("routine-sets-0")))
    XCTAssertTrue(el("routine-sets-0-plus").isHittable)
    XCTAssertTrue(el("routine-sets-0-plus").label.hasPrefix("More sets"), el("routine-sets-0-plus").label)
    shot("routine editor, largest text")
    el("routine-sets-0-plus").tap()
    XCTAssertTrue(shows(el("routine-save")))
    app.navigationBars.buttons["Cancel"].tap()
    app.buttons["Discard changes"].tap()
  }
}
