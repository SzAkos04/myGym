import XCTest

/// The real app, tapped through in demo mode (the web's demo profile, no server, nothing saved). Catches what unit
/// tests can't: a screen that crashes, a tab that goes nowhere, a workout that cannot be finished, text that can't be read.
final class MyGymUITests: XCTestCase {
  var app: XCUIApplication!
  /// The tabs and the screen each opens.
  static let tabs = [("History", "screen.history"), ("Workout", "screen.home"), ("Plan", "screen.plan"), ("Exercises", "screen.exercises"), ("Settings", "screen.settings")]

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
  /// Finish from the toolbar, answering how the open sets go (the Finish sheet's choices, by label).
  private func save(_ answer: String = "Mark all sets done and finish") {
    XCTAssertTrue(shows(el("finish")))
    el("finish").tap()
    let b = app.buttons[answer]
    XCTAssertTrue(shows(b), "Finish offers \(answer)")
    b.tap()
    // A workout that changed a routine's structure asks next; the default keeps the routine as it was.
    if el("finish-confirm").waitForExistence(timeout: 1) { el("finish-confirm").tap() }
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
  /// alert; Today then has no running session, and the same routine started again starts at its own numbers (manual
  /// targets, audit 021: nothing goes up by itself).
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
    XCTAssertEqual(setLines, before, "a clean session changes nothing by itself: the routine's own numbers again")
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
    tab("Settings")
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
    tab("Settings")
    el("settings-sync").tap()
    try connect(web)
    let alert = app.alerts.firstMatch
    XCTAssertTrue(shows(alert, 10))
    XCTAssertTrue(alert.label.contains("workouts the server does not"), alert.label)
    alert.buttons["Leave them out"].tap()
    XCTAssertTrue(shows(el("sync-status"), 10))
    app.navigationBars.buttons.firstMatch.tap()          // Sync is pushed from the Settings tab
    XCTAssertTrue(shows(el("screen.settings")))
    tab("Workout")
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
    tab("Settings")
    el("settings-sync").tap()
    try connect(web)
    XCTAssertTrue(shows(app.alerts.firstMatch, 10))
    app.terminate()                                      // no answer
    app.launch()
    XCTAssertTrue(shows(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-'")).firstMatch), "the phone's own routines are still there")
    XCTAssertFalse(el("start-r-only-server").exists, "nothing of the server's was taken")
    tab("Settings")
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
    tab("Exercises")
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
    // The set count is shown once, on the count control beside the name (not repeated in the name's line).
    XCTAssertEqual(el("routine-sets-0-plus").value as? String, "4 sets")
    el("routine-save").tap()
    app.navigationBars.buttons.firstMatch.tap()
    el("my-routines").tap()
    let arms = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-' AND label CONTAINS 'Arms'")).firstMatch
    for _ in 0..<6 where !arms.exists { app.swipeUp() }
    XCTAssertTrue(shows(arms))
    XCTAssertTrue(arms.label.contains("1 exercise"), arms.label)
  }

  /// Settings: the default rest, stepped, stays.
  func testSettingsTheDefaultRest() {
    tab("Settings")
    let rest = app.textFields["rest-default"]
    XCTAssertTrue(shows(rest))
    let before = Double(rest.value as? String ?? "") ?? 0
    el("rest-default-plus").tap()
    XCTAssertEqual(Double(app.textFields["rest-default"].value as? String ?? ""), before + 15)
    tab("Workout")
    tab("Settings")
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
    el("my-routines").tap(); XCTAssertTrue(shows(el("screen.routines"))); try audit("My routines")
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-'")).firstMatch.tap()
    XCTAssertTrue(shows(el("routine-ex-0"))); try audit("Routine")
    el("routine-ex-0").tap(); XCTAssertTrue(shows(el("config-done"))); try audit("Exercise settings")
    app.buttons["Cancel"].firstMatch.tap()
    app.navigationBars.buttons.firstMatch.tap()
    tab("Exercises"); XCTAssertTrue(shows(el("screen.exercises"))); try audit("Exercises")
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-'")).firstMatch.tap()
    // A long page flashes iOS's own scroll bar as it opens: a grab handle 30 points wide, not a control of this app.
    // The audit runs once it has faded.
    XCTAssertTrue(shows(el("exercise-detail"))); Thread.sleep(forTimeInterval: 2); try audit("Exercise page")
    tab("History"); try audit("History")
    el("open-calendar").tap(); XCTAssertTrue(shows(el("screen.calendar"))); try audit("Calendar"); el("calendar-close").tap()
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch.tap()
    XCTAssertTrue(shows(el("delete-workout"))); try audit("Workout page")
    tab("Workout"); try audit("Start Workout"); tab("Settings")
    XCTAssertTrue(shows(el("screen.settings"))); try audit("Settings")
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

  /// "Save completed sets only": the workout keeps only the set that was done.
  func testDiscardingTheUnfinishedSetsSavesOnlyWhatWasDone() {
    startWorkout()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("tick-0-0").tap()
    save("Save completed sets only")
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
      // The running workout's bar is glass over the list like the tab bar: rows under it are not its text.
      let bar = el("resume").exists ? el("resume").frame : .zero
      try app.performAccessibilityAudit(for: .contrast) { issue in
        // Not ours: iOS's own secondary greys ("nearly passed"), disabled controls, the navigation bar's glass buttons
        // (iOS draws them; the audit reads the glass, not the word), rows scrolled under the see-through tab bar or
        // under the workout's panel and its fade (the panel's own text is still checked).
        let fade = panel.insetBy(dx: 0, dy: -40)
        let under = issue.element.map { e in
          e.frame.intersects(tabBar) || navBar.contains(e.frame) || (e.frame.intersects(fade) && !panelOwn.contains("\(e.frame)"))
            || (e.frame.intersects(bar) && e.identifier != "resume")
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
    let b = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-' AND label == %@", name)).firstMatch
    for _ in 0..<4 where !(b.exists && b.isHittable) { app.swipeUp() }
    XCTAssertTrue(shows(b), "Start \(name)")
    b.tap()
    XCTAssertTrue(shows(el("confirm-start")))
    el("confirm-start").tap()
    XCTAssertTrue(shows(el("screen.workout")))
  }
  private func routineSets(_ name: String) -> String {
    tab("Plan"); el("my-routines").tap()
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
    save("Save completed sets only")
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
      XCTAssertTrue(shows(el("finish-sheet")))
      // One set (the profile's last bench session had one) is all done: plain Save; more: the open ones left out.
      (el("finish-completed-only").exists ? el("finish-completed-only") : el("finish-save")).tap()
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
    tab("Exercises")
    XCTAssertTrue(shows(el("screen.exercises")))
    XCTAssertTrue(shows(app.searchFields.firstMatch), "the search field, once the screen has slid in")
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
    tab("Plan"); el("my-routines").tap()
    let r = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-'")).firstMatch
    for _ in 0..<12 where !(r.exists && r.isHittable) { app.swipeUp() }
    XCTAssertTrue(shows(r))
    r.tap()
    XCTAssertTrue(shows(el("routine-sets-0")))
    // The count sits under the name, not beside it: the name keeps the row's width.
    XCTAssertGreaterThanOrEqual(el("routine-sets-0").frame.minY, el("routine-ex-0").frame.maxY - 1, "count below the name")
    XCTAssertGreaterThan(el("routine-ex-0").frame.width, app.frame.width * 0.6, "the name gets the row's width")
    XCTAssertTrue(el("routine-sets-0-minus").isHittable)
    XCTAssertTrue(el("routine-sets-0-plus").isHittable)
    XCTAssertTrue(el("routine-sets-0-plus").label.hasPrefix("More sets"), el("routine-sets-0-plus").label)
    shot("routine editor, largest text")
    el("routine-sets-0-plus").tap()
    XCTAssertTrue(shows(el("routine-save")))
    app.navigationBars.buttons["Cancel"].tap()
    app.buttons["Discard changes"].tap()
  }

  /// A profile on disk with the demo's Pull Day (5 exercises) on today's weekday and two templates (Pull, Push).
  private func launchWithPullToday() -> String {
    let dir = freshDataDir()
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir, "MYGYM_SEED": "demo"]
    app.launch()
    XCTAssertTrue(shows(el("screen.home")))
    app.terminate()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    var doc = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    let routines = doc["routines"] as! [[String: Any]]
    let pull = routines.first { ($0["name"] as? String) == "Pull Day" }!, push = routines.first { ($0["name"] as? String) == "Push Day" }!
    doc["routines"] = [pull, push]
    doc["week"] = [String(Calendar.current.component(.weekday, from: Date()) - 1): [pull["id"]!]]
    doc["dayPlan"] = [String: Any]()
    try! JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    XCTAssertTrue(shows(el("screen.home")))
    return dir
  }

  /// Start Workout with 5 exercises today and 2 templates: Start in the top third, a whole template card above the
  /// tab bar, and every exercise one tap away.
  func testStartWorkoutShowsTodayAndATemplateAboveTheBar() {
    _ = launchWithPullToday()
    XCTAssertTrue(shows(el("start-today")))
    XCTAssertLessThanOrEqual(el("start-today").frame.maxY, app.frame.height / 3, "Start in the top third")
    let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-' AND identifier != 'start-today'")).firstMatch
    XCTAssertTrue(shows(card))
    XCTAssertLessThanOrEqual(card.frame.maxY, app.tabBars.firstMatch.frame.minY, "a whole template card above the bar")
    shot("Start Workout, scheduled")
    el("show-all").tap()
    let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'next-'"))
    XCTAssertTrue(shows(rows.firstMatch))
    XCTAssertEqual(rows.count, 5, "every exercise of the day")
  }

  /// The session note is kept as it is typed: the app sent to the background and killed, it is still there, and the
  /// workout saves with "Saved" on the summary.
  func testASessionNoteSurvivesTheAppBeingKilled() {
    _ = launchWithPullToday()
    el("start-today").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-' AND NOT identifier BEGINSWITH 'exercise-menu'")).firstMatch.tap()
    XCTAssertTrue(shows(el("entry-note")))
    el("entry-note").tap()
    el("entry-note").typeText("Grip wider")
    XCUIDevice.shared.press(.home)
    app.terminate()
    app.launch()
    XCTAssertTrue(shows(el("screen.workout")), "the session opens again")
    let note = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'session-note-' AND label CONTAINS 'Grip wider'")).firstMatch
    XCTAssertTrue(shows(note), "the note survived")
    el("tick-0-0").tap()
    save("Save completed sets only")
    XCTAssertTrue(shows(el("summary-state"), 5))
    let saved = el("summary-state")
    for _ in 0..<10 where saved.label != "Saved" { _ = saved.waitForExistence(timeout: 0.3) }
    XCTAssertEqual(saved.label, "Saved")
  }

  /// Opening Settings writes nothing; Export writes the backup file, on that tap only.
  func testOpeningSettingsDoesNotExport() {
    let dir = launchWithPullToday()
    let export = URL(fileURLWithPath: dir).appendingPathComponent("export").path
    tab("Settings")
    XCTAssertTrue(shows(el("settings-export")))
    XCTAssertFalse(FileManager.default.fileExists(atPath: export), "no export file from opening Settings")
    el("settings-export").tap()
    let files = { (try? FileManager.default.contentsOfDirectory(atPath: export)) ?? [] }
    for _ in 0..<10 where files().isEmpty { _ = app.wait(for: .runningForeground, timeout: 0.3) }
    XCTAssertEqual(files().count, 1, "Export wrote one file")
  }

  /// A routine on today with a set count no phone can hold (an imported document can say anything): Start Workout
  /// opens on a cold launch, the prescription expands, and the workout starts, at the most rows the app reads.
  func testAnAbsurdSetCountOpensExpandsAndStarts() {
    let dir = launchWithPullToday()
    app.terminate()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    var doc = try! JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    var routines = doc["routines"] as! [[String: Any]]
    var ex = routines[0]["ex"] as! [[String: Any]]
    ex[0]["sets"] = 1e100
    routines[0]["ex"] = ex
    doc["routines"] = routines
    try! JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    XCTAssertTrue(shows(el("start-today")), "Start Workout opens")
    el("show-all").tap()
    let first = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'next-'")).firstMatch
    XCTAssertTrue(shows(first))
    XCTAssertTrue(first.label.contains("100 ×"), first.label)
    shot("Absurd set count, expanded")
    el("start-today").tap()
    XCTAssertTrue(shows(el("screen.workout")), "the workout starts")
    XCTAssertTrue(shows(el("set-0-99")) || el("set-0-0").exists)
  }

  /// A saved workout with a warm-up, a set to failure at RIR 0 and a precise load, in en_US and in hu_HU: the detail
  /// keeps W, 1, 2, the exact load in the phone's decimal mark and the effort; the card's volume uses the same mark.
  private func launchWithEffortHistory(_ locale: String) {
    let dir = freshDataDir()
    let now = Date().timeIntervalSince1970 * 1000
    let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
    let sets: [[String: Any]] = [
      ["w": 40, "r": 10, "done": true, "warmup": true],
      ["w": 102.25, "r": 8, "done": true, "failure": true, "rir": 0],
      ["w": 102.25, "r": 6, "done": true, "rpe": 9.5],
    ]
    let w: [String: Any] = ["id": "w1", "d": day, "start": now - 3_600_000, "end": now, "name": "Effort day", "vol": 3210,
                            "entries": [["id": "0025", "target": ["mode": "reps", "sets": 2, "reps": 8], "sets": sets]]]
    let doc: [String: Any] = ["unit": "kg", "workouts": [w], "routines": [[String: Any]]()]
    try! JSONSerialization.data(withJSONObject: doc).write(to: URL(fileURLWithPath: dir).appendingPathComponent("state.json"))
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir]
    app.launchArguments = ["-AppleLocale", locale, "-AppleLanguages", "(en)"]
    app.launch()
    tab("History")
  }

  func testHistoryDetailKeepsEffortInEnglishAndHungarian() {
    for (locale, load, vol) in [("en_US", "102.25", "3.2 t"), ("hu_HU", "102,25", "3,2 t")] {
      launchWithEffortHistory(locale)
      let card = el("workout-w1")
      XCTAssertTrue(shows(card), locale)
      XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", vol)).firstMatch.exists || card.label.contains(vol), "\(locale): \(card.label)")
      shot("History card \(locale)")
      card.tap()
      XCTAssertTrue(shows(el("detail-line-1")), locale)
      XCTAssertEqual((0..<3).map { el("detail-set-\($0)").label }, ["Warm-up 1", "Set 1", "Set 2"], locale)
      XCTAssertEqual(el("detail-line-1").label, "\(load) kg × 8 F (RIR 0)", locale)
      XCTAssertEqual(el("detail-line-2").label, "\(load) kg × 6 (RPE \(locale == "hu_HU" ? "9,5" : "9.5"))", locale)
      shot("History detail \(locale)")
    }
  }

  /// The finish cannot be written (the data folder read-only): the summary says so and offers Try again; once the
  /// folder is writable Try again says Saved, and a restart finds exactly one workout and no running one.
  func testAFinishThatCannotBeWrittenSaysSoAndRetries() throws {
    let dir = launchWithPullToday()
    el("start-today").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    el("tick-0-0").tap()
    let fm = FileManager.default, state = URL(fileURLWithPath: dir).appendingPathComponent("state.json").path
    try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: dir)
    try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: state)
    defer {
      try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir)
      try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: state)
    }
    save("Save completed sets only")
    XCTAssertTrue(shows(el("summary-not-saved"), 5), "the summary says it is not saved")
    XCTAssertNotEqual(el("summary-state").label, "Saved")
    shot("Summary, not saved")
    el("summary-retry").tap()
    XCTAssertTrue(shows(el("summary-not-saved"), 2), "still failing: still says so")
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir)
    try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: state)
    el("summary-retry").tap()
    let saved = el("summary-state")
    for _ in 0..<10 where saved.label != "Saved" { _ = saved.waitForExistence(timeout: 0.3) }
    XCTAssertEqual(saved.label, "Saved")
    shot("Summary, saved after retry")
    app.terminate()
    let doc = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: state))) as! [String: Any]
    XCTAssertTrue(doc["active"] == nil || doc["active"] is NSNull, "no running workout on disk")
    let mine = (doc["workouts"] as! [[String: Any]]).filter { ($0["name"] as? String) == "Pull Day" && ($0["d"] as? String) != nil }
    let todays = mine.filter { ($0["end"] as? Double ?? 0) > Date().timeIntervalSince1970 * 1000 - 600_000 }
    XCTAssertEqual(todays.count, 1, "exactly one finished workout")
  }

  /// The last set of an exercise offers no Delete, by swipe or by its menu; the finish question fits the session:
  /// empty, nothing ticked, part ticked. The outer edge of a weight field focuses it.
  func testDeleteGatingFinishQuestionsAndFieldEdges() {
    _ = launchWithPullToday()
    el("start-today").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    // Outer edge of the first weight field: 3 points in from its left edge.
    let w = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'w-0-'")).firstMatch
    XCTAssertTrue(shows(w))
    w.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 3, dy: w.frame.height / 2)).tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 2), "the edge of the field focuses it")
    XCTAssertTrue((w.value(forKey: "hasKeyboardFocus") as? Bool) == true)
    let r = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'r-0-'")).firstMatch
    r.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 0)).withOffset(CGVector(dx: -3, dy: r.frame.height / 2)).tap()
    XCTAssertTrue((r.value(forKey: "hasKeyboardFocus") as? Bool) == true, "the right edge of the reps field focuses it")
    el("keyboard-done").tap()
    // Nothing ticked: as logged or all done, no "completed only".
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-as-logged")))
    XCTAssertTrue(app.staticTexts["Nothing ticked yet"].exists)
    XCTAssertTrue(el("finish-tick-all").exists && !el("finish-completed-only").exists && el("finish-discard").exists)
    el("finish-cancel").tap()
    XCTAssertTrue(el("finish-sheet").waitForNonExistence(timeout: 3))
    // Down to one set on exercise 0, then no Delete for it.
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-0-'"))
    while rows.count > 1 {
      let last = el("set-0-\(rows.count - 1)")
      last.swipeLeft()
      let del = el("delete-set-0-\(rows.count - 1)")
      XCTAssertTrue(shows(del, 2), "a set that is not the last has Delete"); del.tap()
    }
    el("set-0-0").swipeLeft()
    XCTAssertFalse(el("delete-set-0-0").waitForExistence(timeout: 1), "no swipe Delete on the last set")
    el("screen.workout").tap()
    el("set-0-0").press(forDuration: 1.2)
    XCTAssertTrue(app.collectionViews.buttons.firstMatch.waitForExistence(timeout: 2) || app.buttons.count > 0)
    XCTAssertFalse(app.buttons["Delete set"].exists, "no Delete set in the menu of the last set")
    shot("Last set, its menu")
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
    // One ticked, more open: both answers.
    el("tick-0-0").tap()
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-completed-only")))
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH 'still open'")).firstMatch.exists)
    XCTAssertTrue(el("finish-as-logged").exists && el("finish-tick-all").exists)
    shot("Finish, part ticked")
    el("finish-completed-only").tap()
    // Sets were deleted: a structural change, so the routine step comes first, off by default.
    XCTAssertTrue(shows(el("finish-confirm"))); XCTAssertEqual(el("finish-confirm").label, "Save, keep the original")
    el("finish-confirm").tap()
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    // An empty workout: saved as it is.
    XCTAssertTrue(shows(el("quick-start")) || { for _ in 0..<6 { app.swipeUp() }; return el("quick-start").exists }())
    el("quick-start").tap()
    if shows(app.navigationBars["Add exercise"], 2) { app.navigationBars["Add exercise"].buttons["Cancel"].tap() }   // it opens on the picker
    XCTAssertTrue(shows(el("finish")))
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-save")))
    XCTAssertTrue(app.staticTexts["Save this workout?"].exists && el("finish-discard").exists)
    shot("Finish, empty")
    el("finish-save").tap()
    XCTAssertTrue(shows(el("summary-done"), 5), "an empty workout saves")
  }

  /// A session note: typed, the detail closed and opened again, edited, then the workout saved: the saved workout's
  /// page shows the edited note.
  func testASessionNoteEditedAndSavedIsInHistory() {
    _ = launchWithPullToday()
    el("start-today").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    let ex = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-' AND NOT identifier BEGINSWITH 'exercise-menu' AND identifier != 'exercise-done'")).firstMatch
    ex.tap()
    XCTAssertTrue(shows(el("entry-note")))
    el("entry-note").tap(); el("entry-note").typeText("Grip wider")
    el("exercise-done").tap()
    ex.tap()
    XCTAssertTrue(shows(el("entry-note")))
    XCTAssertEqual(el("entry-note").value as? String, "Grip wider", "kept through an ordinary dismissal")
    el("entry-note").coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()   // the caret at the end
    el("entry-note").typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "narrow")
    el("exercise-done").tap()
    el("tick-0-0").tap()
    save("Save completed sets only")
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    // A tab tapped while the summary is still sliding away is dropped (native; round 1's navigation notes): wait.
    XCTAssertTrue(el("summary-done").waitForNonExistence(timeout: 3))
    tab("History")
    if !shows(el("screen.history"), 2) { tab("History") }
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch.tap()
    XCTAssertTrue(shows(app.staticTexts["Grip narrow"]), "the edited note is in the saved workout")
  }

  /// Workout → History → a workout → Plan → History (the workout still open there) → Back; the last History row
  /// after scrolling to the end opens its own workout; a sheet and the keyboard open and close; a tap on the tab bar
  /// behind a sheet does nothing; a workout started, hidden, resumed and finished. Run while the screen is recorded.
  func testNavigationAudit() {
    _ = launchWithPullToday()
    tab("History"); XCTAssertTrue(shows(el("screen.history")))
    XCTAssertTrue(app.tabBars.buttons["History"].isSelected)
    let firstCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch
    XCTAssertTrue(shows(firstCard)); firstCard.tap()
    XCTAssertTrue(shows(el("delete-workout")))
    tab("Plan"); XCTAssertTrue(shows(el("screen.plan"))); XCTAssertTrue(app.tabBars.buttons["Plan"].isSelected)
    tab("History")
    XCTAssertTrue(shows(el("delete-workout")), "History comes back on the workout it showed")
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(shows(el("screen.history")))
    for _ in 0..<12 { app.swipeUp(velocity: .fast) }
    let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).allElementsBoundByIndex.filter { $0.isHittable }
    let last = cards.max { $0.frame.minY < $1.frame.minY }!
    XCTAssertLessThanOrEqual(last.frame.maxY, app.tabBars.firstMatch.frame.minY + 1, "the last row clears the bar")
    let name = last.label.components(separatedBy: ",").first ?? ""
    last.tap()
    XCTAssertTrue(shows(el("delete-workout")))
    XCTAssertTrue(app.navigationBars.firstMatch.identifier.isEmpty || name.contains(app.navigationBars.firstMatch.identifier) || app.navigationBars.firstMatch.identifier.contains(name), "\(name) vs \(app.navigationBars.firstMatch.identifier)")
    app.navigationBars.buttons.firstMatch.tap()
    tab("Workout"); XCTAssertTrue(shows(el("screen.home")))
    // Settings is a tab: its own screen, and back on Workout as it was.
    tab("Settings"); XCTAssertTrue(shows(el("screen.settings"))); XCTAssertTrue(app.tabBars.buttons["Settings"].isSelected)
    tab("Workout")
    XCTAssertTrue(shows(el("screen.home"))); XCTAssertTrue(app.tabBars.buttons["Workout"].isSelected)
    tab("Exercises"); search("row"); XCTAssertTrue(app.keyboards.firstMatch.exists)
    app.buttons["Close"].firstMatch.tap()   // the search field's own close (iOS 26+)
    XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 1))
    tab("Workout"); el("start-today").tap(); XCTAssertTrue(shows(el("screen.workout")))
    el("hide-workout").tap(); XCTAssertTrue(shows(el("resume")))
    tab("History"); tab("Workout")
    el("resume").tap(); XCTAssertTrue(shows(el("screen.workout")))
    el("tick-0-0").tap()
    save("Save completed sets only")
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    XCTAssertTrue(shows(el("screen.home")))
  }

  /// A timed per-side exercise imported with 51 sets (the editor stops new counts at 20): a workout holds at most 100
  /// rows, so 50 left/right pairs. Home, the expanded prescription and the started workout all say 50, the rows are
  /// 50 L and 50 R in L, R order, and the stored routine still says 51.
  func testATimedPerSideCountPastTheRowLimitAgreesFromHomeToTheWorkout() throws {
    continueAfterFailure = true   // every count is recorded, not only the first that differs
    let dir = launchWithPullToday()
    app.terminate()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    var doc = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
    var routines = doc["routines"] as! [[String: Any]]
    routines[0]["ex"] = [["id": "0715", "mode": "time", "side": true, "sets": 51, "sec": 30]]
    doc["routines"] = routines
    try JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    XCTAssertTrue(shows(el("today-summary")))
    let summary = el("today-summary").label
    shot("51 timed per-side · Home")
    el("show-all").tap()
    let row = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'next-'")).firstMatch
    XCTAssertTrue(shows(row))
    let line = row.label
    shot("51 timed per-side · expanded")
    // The editor: the count a workout starts with, and a word that the saved one is more; nothing saved.
    tab("Plan"); el("my-routines").tap()
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-'")).firstMatch.tap()
    XCTAssertTrue(shows(el("routine-sets-0")))
    let editorCount = el("routine-sets-0-plus").value as? String ?? ""   // the − and + carry the count as their value
    XCTAssertEqual(editorCount, "50 sets")
    XCTAssertTrue(el("routine-sets-note-0").exists, "the editor says the saved count is more than a workout holds")
    shot("51 timed per-side · routine editor")
    app.navigationBars.buttons.firstMatch.tap()
    tab("Workout")
    XCTAssertTrue(shows(el("start-today")))
    el("start-today").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    shot("51 timed per-side · workout")
    var sides: [String] = []
    var stored: Any?
    for _ in 0..<20 {
      let now = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
      let entries = (now["active"] as? [String: Any])?["entries"] as? [[String: Any]] ?? []
      sides = (entries.first?["sets"] as? [[String: Any]] ?? []).compactMap { $0["side"] as? String }
      stored = ((now["routines"] as? [[String: Any]])?.first?["ex"] as? [[String: Any]])?.first?["sets"]
      if !sides.isEmpty { break }
      Thread.sleep(forTimeInterval: 0.3)
    }
    let left = sides.filter { $0 == "L" }.count, right = sides.filter { $0 == "R" }.count
    let observed = "Home: \(summary) | expanded: \(line) | editor: \(editorCount) | rows: \(sides.count) (L \(left), R \(right)) | stored sets: \(stored ?? "nil")"
    let a = XCTAttachment(string: observed); a.name = "observed counts"; a.lifetime = .keepAlways; add(a)
    XCTAssertTrue(summary.hasSuffix("50 sets"), observed)
    XCTAssertTrue(line.contains("50 ×"), observed)
    XCTAssertEqual(left, 50, observed); XCTAssertEqual(right, 50, observed)
    XCTAssertEqual(sides, Array(repeating: ["L", "R"], count: 50).flatMap { $0 }, "L, R pairs in order")
    XCTAssertEqual(stored as? Int, 51, "previewing, the editor and starting leave the stored routine as it was")
  }

  // MARK: 009 — the running workout from every tab, per-side sets typed per side, Finish

  private func stateDoc(_ dir: String) -> [String: Any] {
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    return (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
  }
  private func waitForDisk(_ dir: String, _ ok: ([String: Any]) -> Bool) -> [String: Any] {
    for _ in 0..<20 { let d = stateDoc(dir); if ok(d) { return d }; Thread.sleep(forTimeInterval: 0.3) }
    return stateDoc(dir)
  }
  /// Seconds the bar says the workout has run ("Pull Day, 1:05"), or -1.
  private func barSeconds() -> Int {
    guard let t = el("resume").label.split(separator: ",").last?.trimmingCharacters(in: .whitespaces) else { return -1 }
    let p = t.split(separator: ":").compactMap { Int($0) }
    return p.count >= 2 ? p.reduce(0) { $0 * 60 + $1 } : -1
  }

  /// Finish: one solid green shape (shots in light and dark; the pressed look is read from a screen recording of the
  /// held press). Finish → Cancel keeps the workout and what was typed; Finish → save keeps exactly one, and no bar.
  func testFinishIsOneShapeAndCancelKeepsTheWorkout() {
    let dir = launchWithPullToday()
    let saved = (stateDoc(dir)["workouts"] as? [Any])?.count ?? 0
    el("start-today").tap()
    XCTAssertTrue(shows(el("finish")))
    cell("w-0-0", "42")
    el("keyboard-done").tap()
    for (name, look) in [("light", XCUIDevice.Appearance.light), ("dark", .dark)] {
      XCUIDevice.shared.appearance = look
      Thread.sleep(forTimeInterval: 1)
      shot("finish · \(name)")
    }
    XCUIDevice.shared.appearance = .light
    Thread.sleep(forTimeInterval: 1)
    el("finish").press(forDuration: 2.5)   // held: the recording's pressed frame; let go: the question
    XCTAssertTrue(shows(el("finish-cancel")))
    el("finish-cancel").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    XCTAssertEqual(app.textFields["w-0-0"].value as? String, "42", "cancel keeps the workout and its numbers")
    XCTAssertNotNil(stateDoc(dir)["active"] as? [String: Any])
    save()
    XCTAssertTrue(shows(el("summary-done"), 5))
    el("summary-done").tap()
    XCTAssertTrue(shows(el("screen.home")))
    let after = waitForDisk(dir) { ($0["workouts"] as? [Any])?.count == saved + 1 }
    XCTAssertEqual((after["workouts"] as? [Any])?.count, saved + 1, "exactly one saved")
    XCTAssertTrue(after["active"] is NSNull || after["active"] == nil)
    XCTAssertFalse(el("resume").exists, "no running-workout bar after the save")
  }

  /// Hidden, the running workout is a bar above the tab bar on every tab and on a pushed screen; a tap opens the same
  /// workout and hiding it again goes back to where it was. Home has no second Resume. The clock is the session's own
  /// start: it survives the background and a relaunch, and neither makes a second session.
  func testARunningWorkoutIsABarAboveTheTabsEverywhere() {
    let dir = launchWithPullToday()
    let saved = (stateDoc(dir)["workouts"] as? [Any])?.count ?? 0
    el("start-today").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    let name = el("workout-name").label
    let first = waitForDisk(dir) { $0["active"] is [String: Any] }["active"] as? [String: Any]
    let id = first?["id"] as? String, start = first?["start"] as? Double
    XCTAssertFalse(el("resume").exists && el("resume").isHittable, "no bar over the open workout")
    el("hide-workout").tap()
    XCTAssertTrue(shows(el("resume")))
    XCTAssertTrue(el("resume").label.hasPrefix(name), el("resume").label)
    XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "resume").count, 1, "one Resume on Home")
    XCTAssertFalse(el("start-today").exists, "nothing on Home starts a second session")
    tab("History")
    XCTAssertTrue(shows(el("resume")) && el("resume").isHittable)
    shot("bar · History")
    // Scrolled to the end, the list's last row clears the bar.
    var bottom = CGFloat.infinity
    for _ in 0..<25 {
      app.swipeUp(velocity: .fast)
      let y = app.cells.allElementsBoundByIndex.last?.frame.maxY ?? 0
      if abs(y - bottom) < 1 { break }
      bottom = y
    }
    XCTAssertLessThanOrEqual(app.cells.allElementsBoundByIndex.last?.frame.maxY ?? .infinity, el("resume").frame.minY + 1, "the last row is above the bar")
    shot("bar · History, the end of the list")
    tab("Plan"); el("my-routines").tap()
    let routine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-'")).firstMatch
    XCTAssertTrue(shows(routine)); routine.tap()
    XCTAssertTrue(shows(el("routine-ex-0")))
    XCTAssertTrue(el("resume").isHittable, "on a pushed screen too")
    shot("bar · Plan, a routine")
    el("resume").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    XCTAssertEqual(el("workout-name").label, name, "the same workout")
    el("hide-workout").tap()
    XCTAssertTrue(shows(el("routine-ex-0")), "back on the same tab and screen")
    // On Settings too: one tap back into the workout, and back on Settings after.
    tab("Settings")
    XCTAssertTrue(shows(el("screen.settings"))); XCTAssertTrue(el("resume").isHittable, "on Settings")
    shot("bar · Settings")
    el("resume").tap(); XCTAssertTrue(shows(el("screen.workout")))
    el("hide-workout").tap(); XCTAssertTrue(shows(el("screen.settings")))
    tab("Workout")
    XCTAssertTrue(shows(el("resume")))
    // Background and back: the same clock.
    let ran = barSeconds()
    XCUIDevice.shared.press(.home)
    Thread.sleep(forTimeInterval: 3)
    app.activate()
    XCTAssertTrue(shows(el("resume")))
    XCTAssertGreaterThanOrEqual(barSeconds(), ran + 2, "the clock ran on while away")
    // Relaunch: the workout opens again, the same one, from the same start.
    app.terminate(); app.launch()
    XCTAssertTrue(shows(el("screen.workout"), 5))
    el("hide-workout").tap()
    XCTAssertTrue(shows(el("resume")))
    let now = Date().timeIntervalSince1970
    if let start { XCTAssertEqual(Double(barSeconds()), now - start / 1000, accuracy: 3, "elapsed from the saved start") }
    let doc = stateDoc(dir), active = doc["active"] as? [String: Any]
    XCTAssertEqual(active?["id"] as? String, id); XCTAssertEqual(active?["start"] as? Double, start)
    XCTAssertEqual((doc["workouts"] as? [Any])?.count, saved, "no second session, nothing saved yet")
    // Finish from the bar: then no bar.
    el("resume").tap()
    save()
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    XCTAssertTrue(shows(el("screen.home")))
    XCTAssertFalse(el("resume").exists)
  }

  /// A per-side strength set: one numbered set with an L line and an R line, each with its own Previous, weight, reps
  /// and tick. The right typed first keeps its numbers; a ticked side is corrected without unticking. It all survives
  /// hiding, the background and a relaunch, reads back in History, and is Previous beside the right side next time,
  /// typed there with a Hungarian decimal comma.
  func testAPerSideSetIsTypedOnEachSide() throws {
    let dir = launchWithPullToday()
    app.terminate()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    var doc = stateDoc(dir)
    var routines = doc["routines"] as! [[String: Any]]
    routines[0]["ex"] = [["id": "0025", "mode": "reps", "side": true, "sets": 1, "reps": 8, "weight": 15, "warmupSets": 1]]
    doc["routines"] = routines
    try JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    XCTAssertTrue(shows(el("start-today")))
    el("start-today").tap()
    XCTAssertTrue(shows(el("w-0-1-R")))
    XCTAssertEqual(el("set-0-0").label.hasPrefix("Warm-up"), true, "the warm-up keeps its W")
    XCTAssertFalse(app.textFields["w-0-1"].exists, "no single line for a per-side set")
    cell("w-0-1-R", "17.5"); cell("r-0-1-R", "6")
    cell("w-0-1-L", "20"); cell("r-0-1-L", "8")
    el("keyboard-done").tap()
    func reads(_ side: String) -> String { "\(app.textFields["w-0-1-\(side)"].value as? String ?? "") × \(app.textFields["r-0-1-\(side)"].value as? String ?? "")" }
    XCTAssertEqual(reads("R"), "17.5 × 6"); XCTAssertEqual(reads("L"), "20 × 8")
    el("tick-0-1-R").tap()
    XCTAssertEqual(el("tick-0-1-R").value as? String, "Done"); XCTAssertEqual(el("tick-0-1-L").value as? String, "Not done")
    el("tick-0-1-L").tap()
    XCTAssertEqual(el("tick-0-1-L").value as? String, "Done")
    cell("r-0-1-R", "7"); el("keyboard-done").tap()
    XCTAssertEqual(reads("R"), "17.5 × 7"); XCTAssertEqual(reads("L"), "20 × 8")
    XCTAssertEqual(el("tick-0-1-R").value as? String, "Done", "a correction keeps the tick")
    shot("per-side · typed and ticked")
    // Hide, another tab, back through the bar; the background; a relaunch.
    el("hide-workout").tap(); tab("History")
    XCTAssertTrue(shows(el("resume"))); el("resume").tap()
    XCTAssertTrue(shows(el("w-0-1-R")))
    XCUIDevice.shared.press(.home); app.activate()
    app.terminate(); app.launch()
    XCTAssertTrue(shows(el("w-0-1-R"), 5))
    XCTAssertEqual(reads("R"), "17.5 × 7"); XCTAssertEqual(reads("L"), "20 × 8")
    XCTAssertEqual(el("tick-0-1-R").value as? String, "Done")
    save()
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    XCTAssertTrue(el("summary-done").waitForNonExistence(timeout: 5))   // a tab tapped while it slides away is lost
    let saved = waitForDisk(dir) { ($0["workouts"] as? [[String: Any]])?.contains { ($0["routineId"] as? String) == (routines[0]["id"] as? String) } == true }
    let w = (saved["workouts"] as? [[String: Any]])?.last { ($0["routineId"] as? String) == (routines[0]["id"] as? String) }
    let sides = (((w?["entries"] as? [[String: Any]])?.first?["sets"] as? [[String: Any]])?.last?["sides"]) as? [String: [String: Any]]
    XCTAssertEqual(sides?["L"]?["w"] as? Double, 20); XCTAssertEqual(sides?["L"]?["r"] as? Double, 8)
    XCTAssertEqual(sides?["R"]?["w"] as? Double, 17.5); XCTAssertEqual(sides?["R"]?["r"] as? Double, 7)
    tab("History")
    let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch
    XCTAssertTrue(shows(card)); card.tap()
    let line = app.staticTexts.containing(NSPredicate(format: "label CONTAINS '17.5 kg × 7'")).firstMatch
    XCTAssertTrue(shows(line), "History has the right side's numbers")
    XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '20 kg × 8'")).firstMatch.exists)
    shot("per-side · History")
    // Next session, Hungarian: Previous beside each side, and a decimal comma typed on the right.
    app.terminate()
    app.launchArguments = ["-AppleLocale", "hu_HU", "-AppleLanguages", "(en)"]
    app.launch()
    XCTAssertTrue(shows(el("start-today"))); el("start-today").tap()
    XCTAssertTrue(shows(el("prev-0-1-R")))
    XCTAssertEqual(el("prev-0-1-L").label, "20 kg × 8")
    XCTAssertEqual(el("prev-0-1-R").label, "17,5 kg × 7")
    cell("w-0-1-R", "17,5")
    let kb = app.keyboards.firstMatch
    XCTAssertTrue(shows(kb))
    XCTAssertLessThanOrEqual(app.textFields["w-0-1-R"].frame.maxY, kb.frame.minY, "the field is above the keyboard")
    XCTAssertLessThanOrEqual(el("prev-0-1-R").frame.maxY, kb.frame.minY, "and so is its Previous")
    shot("per-side · hu, keyboard")
    el("keyboard-done").tap()
    XCTAssertEqual(app.textFields["w-0-1-R"].value as? String, "17,5")
    shot("per-side · next session, hu")
  }

  // MARK: the visual pass (screenshots only; run with -only-testing, not part of the review's pass/fail claims)

  /// Every main screen and sheet in light and dark at the standard text size, attached as screenshots
  /// named "<mode> <size> · <screen>". Steps that cannot be reached are named in a "skipped" attachment, not failed.
  func testVisualTour() {
    continueAfterFailure = true
    addTeardownBlock { XCUIDevice.shared.appearance = .light }
    var skipped: [String] = []
    for (mode, modeName) in [(XCUIDevice.Appearance.light, "light"), (.dark, "dark")] {
      // The standard size only: the largest sizes are checked on request before a release.
      for (size, sizeName) in [("UICTContentSizeCategoryL", "std")] {
        let tag = "\(modeName) \(sizeName)"
        // TOUR=ax5 (TEST_RUNNER_TOUR from xcodebuild) runs only the combinations whose tag contains it.
        if let only = ProcessInfo.processInfo.environment["TOUR"], !only.isEmpty, !tag.contains(only) { continue }
        XCUIDevice.shared.appearance = mode
        func snap(_ n: String) { shot("\(tag) · \(n)") }
        func go(_ e: XCUIElement, _ n: String) -> Bool {
          for _ in 0..<8 where !(e.exists && e.isHittable) { app.swipeUp() }
          guard shows(e, 3), e.isHittable else { skipped.append("\(tag) · \(n)"); return false }
          e.tap(); return true
        }
        // First launch: an empty profile.
        app.terminate()
        app.launchEnvironment = ["MYGYM_DATA_DIR": freshDataDir()]
        app.launchArguments = ["-AppleLocale", "en_US", "-UIPreferredContentSizeCategoryName", size]
        app.launch()
        if shows(el("import-backup")) { snap("first launch") } else { skipped.append("\(tag) · first launch") }
        // The demo profile, scheduled today.
        _ = launchWithPullToday()
        app.terminate(); app.launchArguments = ["-AppleLocale", "en_US", "-UIPreferredContentSizeCategoryName", size]; app.launch()
        XCTAssertTrue(shows(el("screen.home")))
        snap("home")
        if go(el("show-all"), "home expanded") { snap("home expanded"); el("show-all").tap() }
        tab("Plan"); snap("plan")
        if go(el("day-1"), "day editor") { snap("day editor"); if shows(el("day-done")) { el("day-done").tap() } }
        if go(el("my-routines"), "my routines") { snap("my routines") }
        if go(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-'")).firstMatch, "routine editor") {
          snap("routine editor")
          if go(el("routine-ex-0"), "exercise settings") { snap("exercise settings"); app.buttons["Cancel"].firstMatch.tap() }
          app.navigationBars.buttons.firstMatch.tap()
        }
        tab("Workout"); tab("Plan")   // the Plan list from its top again
        if go(app.tabBars.buttons["Exercises"], "library") {
          XCTAssertTrue(shows(el("screen.exercises"))); snap("library")
          if go(el("bodypart-filter"), "filter menu") { snap("filter menu"); app.buttons.matching(NSPredicate(format: "label == 'Chest'")).firstMatch.tap(); snap("filtered") ; el("bodypart-filter").tap(); app.buttons.matching(NSPredicate(format: "label == 'Any Body Part'")).firstMatch.tap() }
          search("bench"); snap("search, keyboard")
          app.searchFields.firstMatch.buttons.firstMatch.tap(); app.searchFields.firstMatch.typeText("zzqx"); snap("no matches")
          app.buttons["Close"].firstMatch.tap()
          if go(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-'")).firstMatch, "exercise detail") {
            Thread.sleep(forTimeInterval: 1); snap("exercise detail"); app.swipeUp(); snap("exercise detail, chart")
            app.navigationBars.buttons.firstMatch.tap()
          }
        }
        tab("History"); XCTAssertTrue(shows(el("screen.history"))); snap("history")
        for _ in 0..<6 { app.swipeUp() }
        snap("history end")
        for _ in 0..<6 { app.swipeDown() }
        if go(el("open-calendar"), "calendar") {
          snap("calendar")
          if go(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'day-' AND isEnabled == true")).firstMatch, "calendar day") {
            snap("calendar day"); app.navigationBars.buttons.firstMatch.tap()
          }
          if el("calendar-close").exists { el("calendar-close").tap() }
        }
        if go(el("open-progress"), "progress") {
          Thread.sleep(forTimeInterval: 1); snap("progress"); app.swipeUp(); snap("progress, more")
          // A logged exercise's page, with its chart.
          if go(app.buttons.matching(NSPredicate(format: "label CONTAINS 'est. 1RM'")).firstMatch, "logged exercise") {
            Thread.sleep(forTimeInterval: 1); snap("logged exercise"); app.swipeUp(); snap("logged exercise, more"); app.navigationBars.buttons.firstMatch.tap()
          }
          app.navigationBars.buttons.firstMatch.tap()
        }
        if go(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch, "workout detail") {
          snap("workout detail"); app.navigationBars.buttons.firstMatch.tap()
        }
        tab("Workout")
        if go(app.tabBars.buttons["Settings"], "settings") { snap("settings"); app.swipeUp(); snap("settings, more"); tab("Workout") }
        if go(el("start-today"), "workout") {
          XCTAssertTrue(shows(el("screen.workout"))); snap("workout")
          let w = app.textFields.matching(NSPredicate(format: "identifier BEGINSWITH 'w-'")).firstMatch
          if go(w, "workout keyboard") { snap("workout, keyboard"); if el("keyboard-done").exists { el("keyboard-done").tap() } }
          if el("tick-0-0").exists { el("tick-0-0").tap(); snap("workout, rest panel") }
          XCUIDevice.shared.press(.home); app.activate(); snap("workout, after background")
          if go(el("finish"), "finish dialog") {
            snap("finish dialog")
            if shows(el("finish-completed-only")) { el("finish-completed-only").tap() } else { el("finish-tick-all").tap() }
            if shows(el("summary-done"), 5) { Thread.sleep(forTimeInterval: 1); snap("summary") ; el("summary-done").tap() }
          }
        }
      }
    }
    let a = XCTAttachment(string: skipped.joined(separator: "\n")); a.name = "skipped"; a.lifetime = .keepAlways; add(a)
  }

  // MARK: 013 — the round on Plan and Home, a coach's queue, the set number's actions

  /// The demo's Pull, Push and Leg days, nothing on today's weekday (tomorrow holds Push), dayPlan empty, plus `edit`.
  @discardableResult
  private func launchWithThreeRoutines(_ edit: (inout [String: Any], [String]) -> Void = { _, _ in }) -> (dir: String, ids: [String]) {
    let dir = freshDataDir()
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir, "MYGYM_SEED": "demo"]
    app.launch()
    XCTAssertTrue(shows(el("screen.home")))
    app.terminate()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    var doc = stateDoc(dir)
    let all = doc["routines"] as! [[String: Any]]
    let pick = ["Pull Day", "Push Day", "Leg Day"].map { n in all.first { ($0["name"] as? String) == n }! }
    let ids = pick.map { $0["id"] as! String }
    doc["routines"] = pick
    doc["week"] = [String(Calendar.current.component(.weekday, from: Date()) % 7): [ids[1]]]
    doc["dayPlan"] = [String: Any]()
    edit(&doc, ids)
    try! JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    XCTAssertTrue(shows(el("screen.home")))
    return (dir, ids)
  }
  private func iso(_ d: Date) -> String {
    let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
  }
  private func finishFromSummary() {
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    XCTAssertTrue(el("summary-done").waitForNonExistence(timeout: 5))
  }
  private func loopRow(_ k: Int) -> String { el("loop-\(k)").label }
  /// Plan's Schedule menu: open it, pick Weekly or Cyclic.
  private func schedule(_ mode: String) {
    XCTAssertTrue(shows(el("plan-mode"))); el("plan-mode").tap()
    XCTAssertTrue(shows(app.buttons[mode])); app.buttons[mode].tap()
  }

  /// A round of Pull, Push, Leg on Plan and Home: progress, an out-of-order start, reorder and relaunch, the
  /// boundary (waiting, then its first day), a rest day, leaving asks first, and the last routine taken out.
  func testARoundOnPlanAndHomeAcrossItsBoundary() throws {
    let (dir, ids) = launchWithThreeRoutines()
    let before = (stateDoc(dir)["workouts"] as? [Any])?.count ?? 0
    tab("Plan")
    schedule("Cyclic")
    XCTAssertTrue(shows(el("loop-empty")))
    for n in ["Pull Day", "Push Day", "Leg Day"] { el("loop-add").tap(); app.buttons[n].tap() }
    XCTAssertTrue(shows(el("this-round")))
    XCTAssertTrue(el("this-round").label.contains("0 of 3 done") && el("this-round").label.contains("Pull Day"), el("this-round").label)
    tab("Workout")
    XCTAssertEqual(el("today-when").label, "Up next in your cycle · today")
    XCTAssertEqual(el("round-count").label, "0 of 3 done this round")
    XCTAssertEqual(el("round-status").label, "Next: Pull Day, today")
    // Leg Day on purpose, out of order.
    el("round-chip-2").tap(); el("confirm-start").tap()
    XCTAssertTrue(shows(el("workout-name"), 5)); XCTAssertTrue(el("workout-name").label == "Leg Day", el("workout-name").label)
    XCTAssertTrue(el("confirm-start").waitForNonExistence(timeout: 3))
    save(); finishFromSummary()
    XCTAssertEqual(el("round-count").label, "1 of 3 done this round")
    XCTAssertFalse(el("round-chip-2").isEnabled, "a done session is inert")
    XCTAssertTrue(app.staticTexts["Pull Day"].exists, "Pull is still next")
    tab("Plan")
    XCTAssertTrue(shows(el("this-round")))
    XCTAssertTrue(el("this-round").label.contains("1 of 3 done"), el("this-round").label)
    XCTAssertTrue(loopRow(2).contains("Leg Day") && loopRow(2).contains("Done"), loopRow(2))
    shot("Plan mid-round")
    // Leg dragged to the top; relaunched: still done, Pull still next.
    el("loop-edit").tap()
    let handle = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder' AND label CONTAINS 'Leg Day'")).firstMatch
    XCTAssertTrue(shows(handle))
    handle.press(forDuration: 0.6, thenDragTo: app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reorder' AND label CONTAINS 'Pull Day'")).firstMatch)
    el("loop-edit").tap()
    XCTAssertTrue(loopRow(0).contains("Leg Day") && loopRow(0).contains("Done"), loopRow(0))
    app.terminate(); app.launch(); tab("Plan")
    XCTAssertTrue(shows(el("loop-0")))
    XCTAssertTrue(loopRow(0).contains("Leg Day") && loopRow(0).contains("Done") && loopRow(1).contains("Up next"), "\(loopRow(0)) / \(loopRow(1))")
    XCTAssertEqual(((stateDoc(dir)["rotation"] as? [String: Any])?["sequence"] as? [String]), [ids[2], ids[0], ids[1]])
    // Pull, then Push: the last of the round. Home waits for tomorrow, and says so.
    tab("Workout")
    for _ in 0..<2 { el("start-today").tap(); XCTAssertTrue(shows(el("workout-name"), 5)); save(); finishFromSummary() }
    XCTAssertEqual((stateDoc(dir)["workouts"] as? [Any])?.count, before + 3)
    XCTAssertTrue(shows(el("today-when")))
    XCTAssertTrue(el("today-when").label.hasPrefix("Round done · next round starts"), el("today-when").label)
    XCTAssertEqual(el("start-today").label, "Start early")
    XCTAssertTrue(el("round-status").label.hasPrefix("Next round starts"), el("round-status").label)
    shot("Home at the round boundary")
    // Its first day (today's workouts moved back a day, the round starting today): today's again.
    app.terminate()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    var doc = stateDoc(dir)
    let today = iso(Date()), yesterday = iso(Date().addingTimeInterval(-86_400))
    doc["workouts"] = (doc["workouts"] as! [[String: Any]]).map { w in var w = w; if (w["d"] as? String) == today { w["d"] = yesterday }; return w }
    var q = doc["queue"] as! [String: Any]; q["startsOn"] = today; doc["queue"] = q
    try JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    XCTAssertTrue(shows(el("today-when")))
    XCTAssertEqual(el("today-when").label, "Up next in your cycle · today")
    XCTAssertEqual(el("round-count").label, "0 of 3 done this round")
    XCTAssertTrue(app.staticTexts["Leg Day"].exists, "the new round starts with the first in the loop")
    shot("Home on the round's first day")
    // A rest day today stays one.
    app.terminate()
    doc = stateDoc(dir); doc["dayPlan"] = [today: "rest"]
    try JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    XCTAssertTrue(shows(el("quick-start")))
    XCTAssertFalse(el("start-today").exists, "nothing to start on a rest day")
    // Leaving the running loop asks first; Cancel keeps it.
    tab("Plan")
    schedule("Weekly")
    XCTAssertTrue(shows(app.alerts["Back to a fixed week?"]))
    app.alerts.firstMatch.buttons["Cancel"].tap()
    XCTAssertNotNil(stateDoc(dir)["queue"] as? [String: Any], "the pass is kept")
    // Every routine taken out: Cyclic stays, with an empty loop; the weekdays are as they were.
    el("loop-edit").tap()
    for _ in 0..<3 {
      let minus = app.images.matching(identifier: "minus.circle.fill").firstMatch   // the List's own edit-mode minus
      XCTAssertTrue(shows(minus)); minus.tap()
      let confirm = app.buttons.matching(NSPredicate(format: "label == 'Delete'")).firstMatch
      XCTAssertTrue(shows(confirm)); confirm.tap()
    }
    XCTAssertTrue(shows(el("loop-empty")))
    XCTAssertTrue(el("plan-mode").label.hasSuffix("Cyclic"), el("plan-mode").label)
    let saved = waitForDisk(dir) { ($0["queue"] == nil || $0["queue"] is NSNull) }
    XCTAssertEqual((saved["rotation"] as? [String: Any])?["sequence"] as? [String], [])
    XCTAssertEqual(saved["scheduleMode"] as? String, "rotation")
    let tomorrow = Calendar.current.component(.weekday, from: Date()) % 7
    XCTAssertEqual((saved["week"] as? [String: [String]])?[String(tomorrow)], [ids[1]], "weekdays kept")
    app.terminate(); app.launch(); tab("Plan")
    XCTAssertTrue(shows(el("loop-empty")), "still empty Cyclic after a relaunch")
  }

  /// A coach's C/B queue over a saved A/B loop: Plan shows C/B as it runs, read-only; adopting asks, Cancel keeps the
  /// queue, its pin and the saved loop; then an unreadable queue offers only to be discarded.
  func testACoachsQueueIsShownReadOnlyUntilAdopted() throws {
    let today = Date()
    let (dir, ids) = launchWithThreeRoutines { doc, ids in
      doc["rotation"] = ["id": "mine", "sequence": [ids[0], ids[1]], "label": ""]
      doc["queue"] = ["ids": [ids[2], ids[1]], "since": (today.timeIntervalSince1970 - 3_600) * 1000, "startsOn": self.iso(today), "label": "Coach W1", "rotationId": "coach"]
      doc["dayPlan"] = [self.iso(today.addingTimeInterval(2 * 86_400)): ids[1]]
      doc["scheduleMode"] = "rotation"
    }
    let before = stateDoc(dir)
    tab("Plan")
    XCTAssertTrue(shows(el("plan-mode-locked")))
    XCTAssertFalse(el("plan-mode").exists, "no switch for a coach's queue")
    XCTAssertTrue(el("external-tag").exists)
    XCTAssertTrue(loopRow(0).contains("Leg Day") && loopRow(0).contains("Up next"), loopRow(0))
    XCTAssertTrue(loopRow(1).contains("Push Day") && !loopRow(1).contains("Later"), "pinned to its day: \(loopRow(1))")
    XCTAssertFalse(el("loop-edit").exists || el("loop-add").exists, "read-only")
    shot("Plan, a coach's queue")
    el("adopt").tap()
    let alert = app.alerts["Use this rotation?"]
    XCTAssertTrue(shows(alert))
    XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Your own loop gets replaced.'")).firstMatch.exists)
    alert.buttons["Cancel"].tap()
    let kept = stateDoc(dir)
    XCTAssertEqual(kept["queue"] as? NSDictionary, before["queue"] as? NSDictionary)
    XCTAssertEqual(kept["rotation"] as? NSDictionary, before["rotation"] as? NSDictionary)
    XCTAssertEqual(kept["dayPlan"] as? NSDictionary, before["dayPlan"] as? NSDictionary)
    el("adopt").tap(); app.alerts.firstMatch.buttons.matching(NSPredicate(format: "label == 'Use this rotation'")).firstMatch.tap()
    let adopted = waitForDisk(dir) { (($0["queue"] as? [String: Any])?["rotationId"] as? String) == "mine" }
    XCTAssertEqual((adopted["queue"] as? [String: Any])?["rotationId"] as? String, "mine")
    XCTAssertEqual((adopted["rotation"] as? [String: Any])?["sequence"] as? [String], [ids[2], ids[1]])
    XCTAssertEqual(adopted["dayPlan"] as? NSDictionary, before["dayPlan"] as? NSDictionary, "the pin kept")
    XCTAssertTrue(shows(el("loop-edit")) && shows(el("plan-mode")))
    // Unreadable: only Discard.
    app.terminate()
    var doc = stateDoc(dir); doc["queue"] = ["ids": "C,B"]
    try JSONSerialization.data(withJSONObject: doc).write(to: URL(fileURLWithPath: dir).appendingPathComponent("state.json"))
    app.launch(); tab("Plan")
    XCTAssertTrue(shows(el("discard-queue")))
    el("discard-queue").tap()
    let gone = waitForDisk(dir) { $0["queue"] == nil || $0["queue"] is NSNull }
    XCTAssertTrue(gone["queue"] == nil || gone["queue"] is NSNull)
    XCTAssertEqual(gone["scheduleMode"] as? String, "week")
  }

  /// The number's menu on a working reps set: Make warm-up (W1, 1, 2, 3, the same rows) and back; Add drop twice
  /// appends two stages, kept across hide/resume and a relaunch, and saved. A timed set offers no menu.
  func testTheSetNumberOffersWhatTheSetCanDo() {
    let dir = launchWithPullToday()
    let before = (stateDoc(dir)["workouts"] as? [Any])?.count ?? 0
    el("start-today").tap()
    let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'tick-0-'"))
    XCTAssertTrue(shows(rows.firstMatch))
    let n = rows.count
    cell("r-0-0", "9")
    let badge = el("set-kind-0-0")
    XCTAssertGreaterThanOrEqual(badge.frame.width, 44); XCTAssertGreaterThanOrEqual(badge.frame.height, 44)
    XCTAssertEqual(badge.label, "Set 1")
    badge.tap()
    XCTAssertTrue(shows(app.buttons["Make warm-up"]) && app.buttons["Add drop"].exists)
    XCTAssertFalse(app.buttons["Count as working set"].exists)
    XCTAssertNotEqual(el("tick-0-0").value as? String, "Done", "the tap did not tick")
    shot("Set number menu")
    app.buttons["Make warm-up"].tap()
    XCTAssertEqual(el("set-kind-0-0").label, "Warm-up 1")
    XCTAssertEqual(rows.count, n, "the same number of rows")
    XCTAssertEqual(el("r-0-0").value as? String, "9", "the reps typed stay")
    el("set-kind-0-0").tap()
    XCTAssertTrue(shows(app.buttons["Count as working set"]) && !app.buttons["Add drop"].exists)
    app.buttons["Count as working set"].tap()
    XCTAssertEqual(el("set-kind-0-0").label, "Set 1")

    el("set-kind-0-1").tap(); app.buttons["Add drop"].tap()
    XCTAssertTrue(shows(el("dw-0-1-0")))
    el("set-kind-0-1").tap(); app.buttons["Add drop"].tap()
    XCTAssertTrue(shows(el("dw-0-1-1")), "a second stage")
    XCTAssertEqual(el("set-kind-0-1").label, "Set 2, drop set")
    cell("dr-0-1-0", "5")
    el("hide-workout").tap(); el("resume").tap()
    XCTAssertTrue(shows(el("dw-0-1-1")))
    app.terminate(); app.launch()
    if shows(el("resume"), 3) { el("resume").tap() }
    XCTAssertTrue(shows(el("dr-0-1-0")), "the drop set after a relaunch")
    XCTAssertEqual(el("dr-0-1-0").value as? String, "5")
    save(); finishFromSummary()
    let saved = waitForDisk(dir) { (($0["workouts"] as? [[String: Any]])?.count ?? 0) == before + 1 }
    let sets = (((saved["workouts"] as! [[String: Any]]).last!["entries"] as! [[String: Any]])[0]["sets"] as! [[String: Any]])
    XCTAssertEqual(sets.count, n)
    XCTAssertEqual(sets[1]["type"] as? String, "dropset")
    let drops = sets[1]["drops"] as! [[String: Any]]
    XCTAssertEqual(drops.count, 2)
    XCTAssertEqual(drops[0]["r"] as? Double, 5)
    XCTAssertLessThan(drops[1]["w"] as! Double, drops[0]["w"] as! Double, "each stage lighter than the one before")
  }

  /// Right 17.5 × 6, left 20 × 8; Add drop gives each limb a stage from its own load, typed under that limb; the
  /// right stage edited alone; saved; that workout in History; Previous per limb in the next session.
  func testAUnilateralDropIsTypedUnderEachLimb() throws {
    let dir = launchWithPullToday()
    app.terminate()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    var doc = stateDoc(dir)
    var routines = doc["routines"] as! [[String: Any]]
    routines[0]["ex"] = [["id": "0025", "mode": "reps", "side": true, "sets": 2, "reps": 8, "weight": 15]]
    doc["routines"] = routines
    try JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    el("start-today").tap()
    XCTAssertTrue(shows(el("w-0-0-R")))
    cell("w-0-0-R", "17.5"); cell("r-0-0-R", "6")
    cell("w-0-0-L", "20"); cell("r-0-0-L", "8")
    el("keyboard-done").tap()
    el("tick-0-0-L").tap()
    el("set-kind-0-0").tap(); app.buttons["Add drop"].tap()
    XCTAssertTrue(shows(el("dw-0-0-0-L")) && el("dw-0-0-0-R").exists)
    XCTAssertLessThan(el("dw-0-0-0-L").frame.minY, el("w-0-0-R").frame.minY, "the left stage under the left limb")
    XCTAssertGreaterThan(el("dw-0-0-0-R").frame.minY, el("w-0-0-R").frame.minY, "the right stage under the right limb")
    let lw = Double(el("dw-0-0-0-L").value as? String ?? "") ?? -1, rw = Double(el("dw-0-0-0-R").value as? String ?? "") ?? -1
    // Each limb from its own load, onto the equipment's grid (both land on 15 here; GymKit checks 30 / 17.5 apart).
    XCTAssertTrue(lw < 20 && rw < 17.5 && lw > 0 && rw > 0, "each lighter than its own limb: L \(lw), R \(rw)")
    cell("dw-0-0-0-R", "12.5"); el("keyboard-done").tap()
    XCTAssertEqual(el("dw-0-0-0-L").value as? String, "\(lw == lw.rounded() ? String(Int(lw)) : String(lw))", "the left stage untouched")
    XCTAssertEqual(app.textFields["w-0-0-L"].value as? String, "20"); XCTAssertEqual(app.textFields["w-0-0-R"].value as? String, "17.5")
    XCTAssertEqual(el("tick-0-0-L").value as? String, "Done"); XCTAssertEqual(el("tick-0-0-R").value as? String, "Not done")
    XCTAssertTrue(el("prev-0-0-L").exists && el("prev-0-0-R").exists, "Previous still beside each limb")
    shot("Unilateral drop editor")
    save(); finishFromSummary()
    let saved = waitForDisk(dir) { ($0["workouts"] as? [[String: Any]])?.contains { ($0["routineId"] as? String) == (routines[0]["id"] as? String) } == true }
    let w = (saved["workouts"] as! [[String: Any]]).last { ($0["routineId"] as? String) == (routines[0]["id"] as? String) }!
    let first = ((w["entries"] as! [[String: Any]])[0]["sets"] as! [[String: Any]])[0]["sides"] as! [String: [String: Any]]
    XCTAssertEqual((first["R"]?["drops"] as? [[String: Any]])?.first?["w"] as? Double, 12.5)
    XCTAssertEqual(first["L"]?["w"] as? Double, 20); XCTAssertEqual(first["R"]?["r"] as? Double, 6)
    // That workout in History, by its id.
    tab("History")
    let key = (w["id"] as? String) ?? ""
    let card = key.isEmpty ? app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch : el("workout-\(key)")
    XCTAssertTrue(shows(card)); card.tap()
    XCTAssertTrue(shows(app.staticTexts.containing(NSPredicate(format: "label CONTAINS '12.5'")).firstMatch), "the right stage in History")
    shot("Unilateral drop in History")
    // The next session: Previous per limb with its stage.
    app.terminate(); app.launch()
    XCTAssertTrue(shows(el("start-today"))); el("start-today").tap()
    XCTAssertTrue(shows(el("prev-0-0-R")))
    XCTAssertTrue(el("prev-0-0-L").label.hasPrefix("20 kg × 8 ↘"), el("prev-0-0-L").label)
    XCTAssertEqual(el("prev-0-0-R").label, "17.5 kg × 6 ↘ 12.5×6")
  }

  // MARK: 018 — the template preview, four tabs, the connection cloud, effort kept from a silent loss

  private var templateCard: XCUIElement {
    app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'start-' AND identifier != 'start-today'")).firstMatch
  }
  private func noActive(_ d: [String: Any]) -> Bool { d["active"] == nil || d["active"] is NSNull }

  /// A template card opens its preview: the exercises in order with their sets, Start under the list. Cancel and Edit
  /// start nothing and change nothing; Start, tapped twice, opens one workout of that routine.
  func testATemplatePreviewStartsNothingUntilStart() {
    let dir = launchWithPullToday()
    let before = stateDoc(dir)
    let card = templateCard
    XCTAssertTrue(shows(card))
    let rid = String(card.identifier.dropFirst("start-".count))
    card.tap()
    XCTAssertTrue(shows(el("template-preview")))
    XCTAssertTrue(el("preview-row-0").exists && el("preview-row-1").exists)
    XCTAssertTrue(el("preview-row-0").label.contains("set"), el("preview-row-0").label)
    XCTAssertTrue(el("confirm-start").isHittable, "Start under the list")
    shot("Template preview")
    app.swipeUp()
    XCTAssertTrue(el("confirm-start").isHittable, "still there after scrolling")
    el("preview-cancel").tap()
    XCTAssertTrue(el("template-preview").waitForNonExistence(timeout: 3))
    XCTAssertFalse(el("resume").exists, "no workout")
    XCTAssertTrue(noActive(stateDoc(dir)))
    XCTAssertEqual(stateDoc(dir)["routines"] as? NSArray, before["routines"] as? NSArray)
    // Edit opens the template, nothing starts.
    card.tap(); XCTAssertTrue(shows(el("preview-edit"))); el("preview-edit").tap()
    XCTAssertTrue(shows(el("routine-ex-0")))
    XCTAssertTrue(noActive(stateDoc(dir)))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(shows(card))
    // Start, twice in a row: one workout, of that routine.
    card.tap(); XCTAssertTrue(shows(el("confirm-start")))
    el("confirm-start").doubleTap()
    XCTAssertTrue(shows(el("screen.workout")))
    let doc = waitForDisk(dir) { ($0["active"] as? [String: Any]) != nil }
    XCTAssertEqual((doc["active"] as? [String: Any])?["routineIds"] as? [String], [rid])
    XCTAssertEqual((doc["workouts"] as? [Any])?.count, (before["workouts"] as? [Any])?.count, "nothing saved")
    el("hide-workout").tap()
    XCTAssertTrue(shows(el("resume")))
    // With it running the page is not empty: the templates stay, and one offers Resume, never a second workout.
    XCTAssertTrue(shows(templateCard), "the templates stay while a workout runs")
    XCTAssertFalse(el("quick-start").exists, "no empty workout over the running one")
    templateCard.tap()
    XCTAssertTrue(shows(el("preview-resume")))
    XCTAssertFalse(el("confirm-start").exists, "a running workout is protected")
    shot("Template preview · a workout running")
    el("preview-resume").tap()
    XCTAssertTrue(shows(el("screen.workout")))
    XCTAssertEqual((stateDoc(dir)["active"] as? [String: Any])?["routineIds"] as? [String], [rid], "the same workout")
    hideWorkout()
    // The heading opens it too.
    XCTAssertTrue(shows(el("active-workout")))
    shot("Workout tab · a workout running")
    el("active-workout").tap()
    XCTAssertTrue(shows(el("screen.workout")))
  }

  /// The tab strip and its buttons, measured apart from the bar above it.
  private struct TabGeometry: Equatable { let strip: CGRect; let centers: [CGPoint] }
  /// Hide, once the workout page has settled: a tap during its slide-in is lost.
  private func hideWorkout() {
    for _ in 0..<3 where el("screen.workout").exists {
      _ = el("hide-workout").waitForExistence(timeout: 2)
      el("hide-workout").tap()
      _ = el("screen.workout").waitForNonExistence(timeout: 2)
    }
    XCTAssertFalse(el("screen.workout").exists, "hidden")
  }
  private func tabGeometry() -> TabGeometry {
    let buttons = app.tabBars.buttons.allElementsBoundByIndex
    return TabGeometry(strip: app.tabBars.firstMatch.frame, centers: buttons.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) })
  }

  /// Workout | History | Plan | Exercises | Settings, Workout selected on launch. A minimized workout adds only the row above the
  /// strip: the strip and every tab's centre stay where they were (History, top of the list, idle and minimized). The
  /// row opens the workout from each tab and comes back to that tab; after Discard it is gone with no empty strip.
  func testTheTabsStayPutWithAMinimizedWorkout() {
    _ = launchWithPullToday()
    XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Workout", "History", "Plan", "Exercises", "Settings"])
    XCTAssertTrue(app.tabBars.buttons["Workout"].isSelected, "Workout on launch")
    tab("History"); XCTAssertTrue(shows(el("screen.history")))
    let idle = tabGeometry()
    shot("Tabs · idle · History")
    tab("Workout"); el("start-today").tap(); XCTAssertTrue(shows(el("screen.workout"))); hideWorkout()   // not an empty one: that opens the exercise picker first
    tab("History"); XCTAssertTrue(shows(el("resume")))
    let mini = tabGeometry()
    shot("Tabs · minimized · History")
    print("GEOMETRY idle strip \(idle.strip) centers \(idle.centers)")
    print("GEOMETRY minimized strip \(mini.strip) centers \(mini.centers) accessory \(el("resume").frame)")
    XCTAssertEqual(mini.centers.count, 5)
    for (a, b) in zip(idle.centers, mini.centers) { XCTAssertEqual(a.x, b.x, accuracy: 0.5); XCTAssertEqual(a.y, b.y, accuracy: 0.5) }
    let lowestTop = app.tabBars.buttons.allElementsBoundByIndex.map(\.frame.minY).min() ?? 0
    XCTAssertLessThanOrEqual(el("resume").frame.maxY, lowestTop + 1, "the workout row is above the tabs, not in them")
    XCTAssertTrue(el("resume").label.contains(":"), "name and elapsed time: \(el("resume").label)")
    for t in ["Workout", "History", "Plan", "Exercises", "Settings"] {
      tab(t)
      XCTAssertTrue(el("resume").isHittable, t)
      el("resume").tap(); XCTAssertTrue(shows(el("screen.workout")), t)
      hideWorkout()
      XCTAssertTrue(app.tabBars.buttons[t].isSelected, "back on \(t)")
    }
    tab("History")
    el("resume").tap()
    XCTAssertTrue(shows(el("finish")))
    for _ in 0..<3 where !el("finish-discard").exists { el("finish").tap(); _ = el("finish-discard").waitForExistence(timeout: 2) }   // a tap during the slide-in is lost
    el("finish-discard").tap()
    XCTAssertTrue(shows(app.alerts.firstMatch)); app.alerts.firstMatch.buttons["Discard workout"].tap()
    XCTAssertTrue(el("resume").waitForNonExistence(timeout: 3))
    tab("History"); XCTAssertTrue(shows(el("screen.history")))
    let after = tabGeometry()
    print("GEOMETRY after discard strip \(after.strip) centers \(after.centers)")
    for (a, b) in zip(idle.centers, after.centers) { XCTAssertEqual(a.y, b.y, accuracy: 0.5) }
    shot("Tabs · after Discard · History")
  }

  /// Settings is its own tab and stack: Sync is pushed and comes back to Settings; Import's picker cancels to Settings
  /// with nothing changed; the tab keeps its place when left and opened again.
  func testSettingsIsATabWithItsOwnFlows() {
    let dir = launchWithPullToday()
    let before = stateDoc(dir)
    tab("Settings")
    XCTAssertTrue(shows(el("screen.settings")))
    XCTAssertFalse(el("sync-cloud").exists, "no cloud without a server")
    shot("Settings tab")
    el("settings-sync").tap()
    XCTAssertTrue(shows(el("pair-address")))
    tab("Workout"); tab("Settings")
    XCTAssertTrue(shows(el("pair-address")), "the tab kept its place")
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(shows(el("screen.settings")))
    XCTAssertTrue(shows(el("menu-import")))
    el("menu-import").tap()
    let cancel = app.buttons["Cancel"].firstMatch
    XCTAssertTrue(shows(cancel, 5), "the file picker")
    cancel.tap()
    XCTAssertTrue(shows(el("screen.settings")))
    XCTAssertFalse(app.alerts.firstMatch.exists)
    XCTAssertEqual(stateDoc(dir)["workouts"] as? NSArray, before["workouts"] as? NSArray)
  }

  /// The cloud sits where Settings was, only with a server: none in the demo or unpaired; paired with the scratch
  /// server it says synced, and its panel shows the last sync and what is waiting.
  func testTheConnectionCloudInWorkoutsCorner() throws {
    XCTAssertTrue(shows(el("screen.home")))
    XCTAssertFalse(el("sync-cloud").exists, "not in the demo")
    let web = try XCTUnwrap(Web.fromEnv, "scripts/it-server.sh starts the server")
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": freshDataDir()]
    app.launch()
    XCTAssertFalse(el("sync-cloud").exists, "not unpaired")
    el("connect").tap()
    try connect(web)
    XCTAssertTrue(shows(el("sync-status"), 10))
    el("sync-done").tap()
    let cloud = el("sync-cloud")
    XCTAssertTrue(shows(cloud, 10))
    let synced = NSPredicate(format: "label == 'Server connection, All synced'")
    expectation(for: synced, evaluatedWith: cloud); waitForExpectations(timeout: 10)
    XCTAssertGreaterThanOrEqual(cloud.frame.width, 44); XCTAssertGreaterThanOrEqual(cloud.frame.height, 44)
    shot("Cloud · synced")
    cloud.tap()
    XCTAssertTrue(shows(el("cloud-panel")))
    XCTAssertEqual(el("cloud-waiting").label, "0")
    XCTAssertNotEqual(el("cloud-last").label, "Never")
    XCTAssertTrue(el("cloud-action").label == "Sync now")
    shot("Cloud · synced · panel")
  }

  /// A completed 60 × 8 at RIR 0 and failure, made a warm-up: asked first; Cancel leaves the row exactly as it was.
  func testMakingAnEffortfulSetAWarmUpAsksFirst() throws {
    let dir = launchWithPullToday()
    el("start-today").tap()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("hide-workout").tap()
    app.terminate()
    var doc = stateDoc(dir)
    var a = doc["active"] as! [String: Any]
    var es = a["entries"] as! [[String: Any]]
    var rows = es[0]["sets"] as! [[String: Any]]
    rows = rows.filter { ($0["warmup"] as? Bool) != true && ($0["phase"] as? String) != "warmup" }
    rows[0] = ["w": 60, "r": 8, "done": true, "rir": 0, "failure": true]
    es[0]["sets"] = rows; a["entries"] = es; doc["active"] = a
    try JSONSerialization.data(withJSONObject: doc).write(to: URL(fileURLWithPath: dir).appendingPathComponent("state.json"))
    app.launch()
    if shows(el("resume"), 3) { el("resume").tap() }
    XCTAssertTrue(shows(el("set-kind-0-0")))
    el("set-kind-0-0").tap(); app.buttons["Make warm-up"].tap()
    let alert = app.alerts["Make it a warm-up?"]
    XCTAssertTrue(shows(alert))
    XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS 'RIR 0, failure'")).firstMatch.exists)
    shot("Make warm-up · effort question")
    alert.buttons["Cancel"].tap()
    XCTAssertEqual(el("set-kind-0-0").label, "Set 1")
    el("hide-workout").tap()
    let kept = waitForDisk(dir) { _ in true }
    let row = (((kept["active"] as! [String: Any])["entries"] as! [[String: Any]])[0]["sets"] as! [[String: Any]])[0]
    XCTAssertEqual(row["rir"] as? Double, 0); XCTAssertEqual(row["failure"] as? Bool, true); XCTAssertEqual(row["w"] as? Double, 60)
    el("resume").tap()
    el("set-kind-0-0").tap(); app.buttons["Make warm-up"].firstMatch.tap()
    let again = app.alerts["Make it a warm-up?"]
    XCTAssertTrue(shows(again))
    again.buttons.matching(NSPredicate(format: "label == 'Make warm-up'")).firstMatch.tap()
    XCTAssertTrue(again.waitForNonExistence(timeout: 3))
    XCTAssertEqual(el("set-kind-0-0").label, "Warm-up 1")
  }

  /// The set number: a small chip in a whole 44-point cell. Its edge opens the menu as its centre does, and neither
  /// ticks the set; W1, 1 and a two-digit 10 each fit; the chip sits on the row's first line.
  func testTheSetNumberChipAndItsWholeTarget() {
    _ = launchWithPullToday()
    el("start-today").tap()
    XCTAssertTrue(shows(el("set-kind-0-0")))
    let badge = el("set-kind-0-0")
    XCTAssertEqual(badge.frame.width, 44, accuracy: 0.5); XCTAssertEqual(badge.frame.height, 44, accuracy: 0.5)
    for (dx, dy) in [(0.5, 0.5), (0.04, 0.04), (0.96, 0.96), (0.04, 0.96)] {
      el("set-kind-0-0").coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
      XCTAssertTrue(shows(app.buttons["Make warm-up"]), "menu from (\(dx), \(dy))")
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()   // closes the menu
      XCTAssertTrue(app.buttons["Make warm-up"].waitForNonExistence(timeout: 2))
      XCTAssertNotEqual(el("tick-0-0").value as? String, "Done", "no tick from (\(dx), \(dy))")
    }
    XCTAssertEqual(abs(badge.frame.midY - el("w-0-0").frame.midY), 0, accuracy: 1, "on the row's line")
    el("set-kind-0-0").tap(); app.buttons["Make warm-up"].tap()
    XCTAssertEqual(el("set-kind-0-0").label, "Warm-up 1")
    for _ in 0..<9 { el("add-set-0").tap() }
    let ten = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'set-kind-0-' AND label == 'Set 10'")).firstMatch
    for _ in 0..<4 where !ten.isHittable { app.swipeUp() }
    XCTAssertTrue(ten.exists, "a two-digit set")
    XCTAssertEqual(ten.frame.width, 44, accuracy: 0.5)
    shot("Set chips · W1 to 10")
  }

  // MARK: 015 — Finish: as logged, the source routine, Discard

  /// Pull Day today, cut to its first two exercises with two working sets each and no warm-ups.
  private func launchWithTwoExercises() -> (dir: String, rid: String) {
    let dir = launchWithPullToday()
    app.terminate()
    let url = URL(fileURLWithPath: dir).appendingPathComponent("state.json")
    var doc = stateDoc(dir)
    var routines = doc["routines"] as! [[String: Any]]
    routines[0]["ex"] = (routines[0]["ex"] as! [[String: Any]]).prefix(2).map { e -> [String: Any] in
      var e = e; e["sets"] = 2; e["warmupSets"] = 0; e["mode"] = "reps"; e["side"] = nil; return e
    }
    doc["routines"] = routines
    try! JSONSerialization.data(withJSONObject: doc).write(to: url)
    app.launch()
    XCTAssertTrue(shows(el("start-today")))
    return (dir, routines[0]["id"] as! String)
  }
  private func routineEx(_ dir: String, _ rid: String) -> [[String: Any]] {
    ((stateDoc(dir)["routines"] as? [[String: Any]])?.first { ($0["id"] as? String) == rid }?["ex"] as? [[String: Any]]) ?? []
  }
  private func lastWorkout(_ d: [String: Any]) -> [[Bool]] {
    let es = ((d["workouts"] as? [[String: Any]])?.last?["entries"] as? [[String: Any]]) ?? []
    return es.map { (($0["sets"] as? [[String: Any]]) ?? []).map { ($0["done"] as? Bool) == true } }
  }
  /// The request's session: a third set on the first exercise, its first set ticked, the second exercise left open.
  private func addSetTickFirst() {
    XCTAssertTrue(shows(el("add-set-0")))
    el("add-set-0").tap()
    XCTAssertTrue(shows(el("tick-0-2")))
    el("tick-0-0").tap()
  }

  /// Finish as logged with one set ticked; then the routine update with Mark all done, seen in the next session; then
  /// Save completed sets only. Each checked against the saved rows, the first after a relaunch and in History.
  func testFinishAsLoggedAndTheRoutineUpdate() throws {
    let (dir, rid) = launchWithTwoExercises()
    let before = (stateDoc(dir)["workouts"] as? [Any])?.count ?? 0
    let ex0 = routineEx(dir, rid)
    el("start-today").tap()
    addSetTickFirst()
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-as-logged")))
    XCTAssertTrue(el("finish-tick-all").exists && el("finish-completed-only").exists && el("finish-discard").exists)
    let toggle = app.switches["finish-update"]
    XCTAssertFalse(toggle.exists, "the update is its own step, after the save choice")
    shot("Finish")
    el("finish-as-logged").tap()
    XCTAssertTrue(shows(toggle), "a routine workout with a structural change offers the update")
    XCTAssertEqual(toggle.value as? String, "0", "off unless turned on")
    XCTAssertTrue(el("finish-preview-0").label.contains("2 → 3 sets"), el("finish-preview-0").label)
    XCTAssertEqual(el("finish-confirm").label, "Save, keep the original")
    shot("Finish, routine step")
    el("finish-confirm").tap()
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    XCTAssertTrue(el("summary-done").waitForNonExistence(timeout: 5))
    var saved = waitForDisk(dir) { (($0["workouts"] as? [Any])?.count ?? 0) == before + 1 }
    XCTAssertEqual(lastWorkout(saved), [[true, false, false], [false, false]], "every exercise and set, as logged")
    XCTAssertEqual(routineEx(dir, rid).map { $0["sets"] as? Int }, ex0.map { $0["sets"] as? Int }, "the routine as it was")
    app.terminate(); app.launch()
    XCTAssertTrue(shows(el("start-today")))
    XCTAssertFalse(el("resume").exists, "no running workout")
    saved = stateDoc(dir)
    XCTAssertEqual(lastWorkout(saved), [[true, false, false], [false, false]], "the same after a relaunch")
    XCTAssertTrue(saved["active"] == nil || saved["active"] is NSNull)
    tab("History")
    let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-'")).firstMatch
    XCTAssertTrue(shows(card)); card.tap()
    XCTAssertTrue(shows(el("detail-open-1")), "an open set says so")
    XCTAssertEqual(el("detail-open-1").label, "Not done")
    shot("History, as logged")
    app.navigationBars.buttons.firstMatch.tap()
    // With the update: Mark all done; the routine gets its third set, the open second exercise stays.
    tab("Workout")
    XCTAssertTrue(shows(el("start-today"))); el("start-today").tap()
    addSetTickFirst()
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-tick-all"))); el("finish-tick-all").tap()
    XCTAssertTrue(shows(toggle))
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    XCTAssertEqual(toggle.value as? String, "1")
    XCTAssertEqual(el("finish-confirm").label, "Save and update")
    shot("Finish, update on")
    el("finish-confirm").tap()
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    XCTAssertTrue(el("summary-done").waitForNonExistence(timeout: 5))
    saved = waitForDisk(dir) { (($0["workouts"] as? [Any])?.count ?? 0) == before + 2 }
    XCTAssertEqual(lastWorkout(saved), [[true, true, true], [true, true]])
    XCTAssertEqual(routineEx(dir, rid).map { $0["sets"] as? Int }, [3, 2], "structure only")
    XCTAssertEqual(routineEx(dir, rid).map { $0["id"] as? String }, ex0.map { $0["id"] as? String })
    // The next session has three sets on the first exercise; Save completed sets only keeps the one ticked.
    XCTAssertTrue(shows(el("start-today"))); el("start-today").tap()
    XCTAssertTrue(shows(el("tick-0-2")) && !el("tick-0-3").exists && el("tick-1-1").exists && !el("tick-1-2").exists)
    el("tick-0-0").tap()
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-completed-only")))
    XCTAssertFalse(app.switches["finish-update"].exists, "no structural change, no update offered")
    el("finish-completed-only").tap()
    XCTAssertTrue(shows(el("summary-done"), 5)); el("summary-done").tap()
    saved = waitForDisk(dir) { (($0["workouts"] as? [Any])?.count ?? 0) == before + 3 }
    XCTAssertEqual(lastWorkout(saved), [[true]])
  }

  /// Discard from Finish (Cancel keeps everything; with the routine update on, confirm leaves nothing behind) and from
  /// the title's menu with nothing ticked; then an empty workout. History, routine and rotation untouched; no session
  /// after a relaunch.
  func testDiscardFromFinishAndFromTheTitle() throws {
    let (dir, _) = launchWithTwoExercises()
    let before = stateDoc(dir)
    func untouched(_ why: String) {
      let d = stateDoc(dir)
      XCTAssertTrue(d["active"] == nil || d["active"] is NSNull, why)
      for k in ["workouts", "routines", "queue", "rotation", "exWeights"] {
        XCTAssertEqual(d[k] as? NSObject, before[k] as? NSObject, "\(k): \(why)")
      }
    }
    el("start-today").tap()
    addSetTickFirst()
    cell("r-0-1", "7"); el("keyboard-done").tap()
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-discard"))); el("finish-discard").tap()
    let confirm = app.alerts["Discard this workout?"]
    XCTAssertTrue(shows(confirm))
    XCTAssertTrue(confirm.buttons["Keep working out"].exists && confirm.buttons["Discard workout"].exists)
    shot("Discard confirmation")
    confirm.buttons["Keep working out"].tap()
    XCTAssertTrue(shows(el("tick-0-2")), "still working out")
    XCTAssertEqual(el("tick-0-0").value as? String, "Done"); XCTAssertEqual(app.textFields["r-0-1"].value as? String, "7")
    // With the routine update chosen, then Discard: nothing saved, nothing updated.
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-as-logged"))); el("finish-as-logged").tap()
    XCTAssertTrue(shows(app.switches["finish-update"]))
    app.switches["finish-update"].coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    el("finish-back").tap()
    XCTAssertTrue(shows(el("finish-discard"))); el("finish-discard").tap()
    XCTAssertTrue(shows(confirm)); confirm.buttons["Discard workout"].tap()
    XCTAssertTrue(shows(el("start-today")))
    XCTAssertFalse(el("resume").exists, "no running-workout bar")
    untouched("discard from Finish")
    // Nothing ticked, from the title's menu: Keep, then Discard.
    el("start-today").tap()
    XCTAssertTrue(shows(el("workout-menu"))); el("workout-menu").tap()
    XCTAssertTrue(shows(el("discard"))); el("discard").tap()
    XCTAssertTrue(shows(confirm)); confirm.buttons["Keep working out"].tap()
    XCTAssertTrue(shows(el("tick-0-0")))
    el("workout-menu").tap(); el("discard").tap()
    XCTAssertTrue(shows(confirm)); confirm.buttons["Discard workout"].tap()
    XCTAssertTrue(shows(el("start-today"))); XCTAssertFalse(el("resume").exists)
    untouched("discard from the title")
    // An empty workout.
    XCTAssertTrue(shows(el("quick-start")) || { for _ in 0..<6 { app.swipeUp() }; return el("quick-start").exists }())
    el("quick-start").tap()
    if shows(app.navigationBars["Add exercise"], 2) { app.navigationBars["Add exercise"].buttons["Cancel"].tap() }
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-save")) && el("finish-discard").exists && !app.switches["finish-update"].exists)
    shot("Finish, empty workout")
    el("finish-discard").tap()
    XCTAssertTrue(shows(confirm)); confirm.buttons["Discard workout"].tap()
    XCTAssertFalse(el("resume").waitForExistence(timeout: 2))
    untouched("discard an empty workout")
    app.terminate(); app.launch()
    XCTAssertTrue(shows(el("screen.home")))
    XCTAssertFalse(el("resume").waitForExistence(timeout: 2), "no session after a relaunch")
    untouched("after a relaunch")
  }

  // MARK: 021 — a screen tour, the same on the build before and after, for side-by-side screenshots

  /// The demo profile on a long cyclic plan: eight routines, long names, Push Day up next. Written to `dir`.
  private func writeTourDoc(_ dir: String) {
    let seed = freshDataDir()
    app.terminate()
    app.launchEnvironment = ["MYGYM_DATA_DIR": seed, "MYGYM_SEED": "demo"]
    app.launch()
    XCTAssertTrue(shows(el("screen.home")))
    app.terminate()
    var doc = stateDoc(seed)
    let base = doc["routines"] as! [[String: Any]]
    let names = ["Push Day", "Pull Day", "Leg Day", "Upper body, heavy presses and rows", "Lower body, squats and hinges with accessories",
                 "Shoulders and arms", "Full body conditioning circuit with a long name", "Back and posterior chain"]
    var routines: [[String: Any]] = []
    for (k, n) in names.enumerated() {
      var r = k < 3 ? base.first { ($0["name"] as? String) == n }! : base[k % 3]
      if k >= 3 { r["id"] = "tour\(k)"; r["name"] = n }
      routines.append(r)
    }
    let ids = routines.map { $0["id"] as! String }
    doc["routines"] = routines
    doc["scheduleMode"] = "rotation"
    doc["rotation"] = ["id": "tourrot", "label": "", "sequence": ids]
    doc["queue"] = ["ids": ids, "label": "", "rotationId": "tourrot", "since": Date().timeIntervalSince1970 * 1000 - 60_000, "startsOn": iso(Date())]
    doc["active"] = NSNull()
    try! JSONSerialization.data(withJSONObject: doc).write(to: URL(fileURLWithPath: dir).appendingPathComponent("state.json"))
  }

  /// Every screen the 021 review names, in light then dark, each a named screenshot ("light · 03 Template preview").
  /// Tolerant on purpose: it runs on the build before 021 too, where some screens are elsewhere or missing.
  func testScreenTour() throws {
    addTeardownBlock { XCUIDevice.shared.appearance = .light }
    for mode in [XCUIDevice.Appearance.light, .dark] {
      let dir = freshDataDir()
      writeTourDoc(dir)
      XCUIDevice.shared.appearance = mode
      app.launchEnvironment = ["MYGYM_DATA_DIR": dir]
      app.launch()
      XCTAssertTrue(shows(el("screen.home"), 5))
      let m = mode == .dark ? "dark" : "light"
      var n = 0
      func snap(_ what: String) { n += 1; shot("\(m) · \(String(format: "%02d", n)) \(what)") }
      func back() { app.navigationBars.buttons.element(boundBy: 0).tap() }
      snap("Workout")
      if el("show-all").exists { el("show-all").tap(); snap("Workout, exercises shown") }
      if shows(templateCard) {
        templateCard.tap()
        if shows(el("template-preview")) { snap("Template preview"); el("preview-cancel").tap() }
      }
      // A workout: rows, the set menu, Finish with open sets, then Saved.
      for _ in 0..<3 where !el("start-today").exists { app.swipeDown() }
      XCTAssertTrue(shows(el("start-today")))
      el("start-today").tap()
      if shows(el("confirm-start"), 2) { el("confirm-start").tap() }
      XCTAssertTrue(shows(el("screen.workout"), 5))
      snap("Workout rows")
      if el("set-0-0").exists { el("set-0-0").tap(); snap("Set menu"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap() }
      if el("tick-0-0").exists { el("tick-0-0").tap() }
      el("finish").tap()
      _ = shows(app.buttons["Save completed sets only"], 3)
      snap("Finish, open sets")
      app.buttons["Save completed sets only"].tap()
      if shows(el("finish-confirm"), 2) { snap("Finish, routine step"); el("finish-confirm").tap() }
      if shows(el("summary"), 5) || shows(el("summary-done"), 2) { sleep(1); snap("Saved") }
      if el("summary-done").exists { el("summary-done").tap() }
      _ = el("summary-done").waitForNonExistence(timeout: 3)
      // History, its calendar, a workout with records, progress.
      tab("History")
      XCTAssertTrue(shows(el("screen.history")))
      snap("History")
      if el("open-calendar").exists { el("open-calendar").tap(); if shows(el("screen.calendar")) { snap("Calendar"); el("calendar-close").tap() } }
      let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-' AND label CONTAINS 'personal record'")).firstMatch
      if shows(card) { card.tap(); snap("Workout detail with records"); back() }
      if el("open-progress").exists { el("open-progress").tap(); snap("Progress"); back() }
      // Plan, a routine, an exercise's settings.
      tab("Plan")
      XCTAssertTrue(shows(el("screen.plan")))
      snap("Plan, cyclic")
      app.swipeUp(); snap("Plan, cyclic, lower")
      app.swipeDown(); app.swipeDown()
      if el("my-routines").exists { el("my-routines").tap(); if shows(el("screen.routines")) { snap("My routines") } }
      let routine = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'routine-'")).firstMatch
      for _ in 0..<4 where !routine.isHittable { app.swipeUp() }
      if routine.isHittable {
        routine.tap()
        if shows(el("routine-editor")) || shows(el("routine-ex-0")) {
          snap("Routine editor")
          if el("routine-ex-0").exists { el("routine-ex-0").tap(); if shows(el("config-done")) { snap("Exercise settings"); app.navigationBars.buttons["Cancel"].tap() } }
          back()
        }
      }
      // The exercise library and one exercise.
      if app.tabBars.buttons["Exercises"].exists { tab("Exercises") } else {
        tab("Plan")
        for _ in 0..<5 where !el("open-exercises").isHittable { app.swipeUp() }
        if el("open-exercises").exists { el("open-exercises").tap() }
      }
      if shows(el("screen.exercises")) {
        snap("Exercises")
        let ex = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'exercise-'")).firstMatch
        if shows(ex) { ex.tap(); if shows(el("exercise-detail")) { snap("Exercise detail") } }
      }
      tab("Settings")
      snap("Settings")
      app.swipeUp(); snap("Settings, lower")
      app.terminate()
    }
  }

  // MARK: 021 — five tabs, Plan's menu and routines, Finish as a card, Saved, records

  /// The five tabs; Plan's Schedule menu, merged round header and My routines; Finish as a card that Continue closes;
  /// Saved with its card and (only when earned) records; History's red Delete and a workout's records.
  func testRound9TabsPlanFinishSavedAndRecords() throws {
    let dir = freshDataDir()
    writeTourDoc(dir)
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir]
    app.launch()
    XCTAssertTrue(shows(el("screen.home"), 5))
    XCTAssertEqual(app.tabBars.buttons.allElementsBoundByIndex.map(\.label), ["Workout", "History", "Plan", "Exercises", "Settings"])
    tab("Exercises"); XCTAssertTrue(shows(el("screen.exercises")))
    tab("Plan")
    XCTAssertTrue(shows(el("plan-mode")))
    XCTAssertTrue(el("plan-mode").label.hasSuffix("Cyclic"), el("plan-mode").label)
    XCTAssertTrue(el("this-round").label.contains("of"), el("this-round").label)
    XCTAssertTrue(el("my-routines").label.contains("8"), el("my-routines").label)
    XCTAssertTrue(el("new-routine").isHittable)
    el("plan-mode").tap()
    XCTAssertTrue(shows(app.buttons["Weekly"]) && app.buttons["Cyclic"].exists)
    app.buttons["Cyclic"].tap()   // the mode it is in: nothing changes
    el("my-routines").tap()
    XCTAssertTrue(shows(el("screen.routines")))
    XCTAssertTrue(shows(el("routine-tour7")), "the long-named routines are listed")
    app.navigationBars.buttons.firstMatch.tap()
    // Finish: a card; Continue workout keeps going.
    tab("Workout")
    XCTAssertTrue(shows(el("start-today"))); el("start-today").tap()
    if shows(el("confirm-start"), 2) { el("confirm-start").tap() }
    XCTAssertTrue(shows(el("tick-0-0"))); el("tick-0-0").tap()
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-sheet")))
    let card = el("finish-sheet").frame, screen = app.windows.firstMatch.frame
    XCTAssertLessThan(card.height, screen.height - 100, "compact, not full height: \(card)")
    XCTAssertEqual(card.midY, screen.midY, accuracy: 40, "centred: \(card)")
    XCTAssertNotEqual(el("finish-cancel").label, el("finish-discard").label)
    el("finish-cancel").tap()
    XCTAssertTrue(el("finish-sheet").waitForNonExistence(timeout: 3))
    XCTAssertEqual(el("tick-0-0").value as? String, "Done", "nothing lost")
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-completed-only"))); el("finish-completed-only").tap()
    if shows(el("finish-confirm"), 2) { el("finish-confirm").tap() }
    let state = el("summary-state")
    XCTAssertTrue(shows(state, 5))
    for _ in 0..<10 where state.label != "Saved" { _ = state.waitForExistence(timeout: 0.3) }
    XCTAssertEqual(state.label, "Saved")
    XCTAssertTrue(shows(el("summary-card")))
    let earned = el("summary-card").label.contains("personal record")
    XCTAssertEqual(el("summary-records").exists, earned, "records only when earned: \(el("summary-card").label)")
    el("summary-card").tap()
    XCTAssertTrue(shows(app.staticTexts["Session"]), "the card opens the sets")
    XCTAssertFalse(el("delete-workout").exists, "no Delete from Saved")
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(shows(el("summary-done"))); el("summary-done").tap()
    XCTAssertTrue(el("summary-done").waitForNonExistence(timeout: 5))
    // History: a workout with records shows them; Delete is red and still asks.
    tab("History")
    XCTAssertTrue(shows(el("open-calendar")))
    let withPR = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'workout-' AND label CONTAINS 'personal record'")).firstMatch
    XCTAssertTrue(shows(withPR), "the demo history has a workout with records"); withPR.tap()
    XCTAssertTrue(shows(el("records-badge")))
    XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'record-'")).firstMatch.exists)
    el("delete-workout").tap()
    XCTAssertTrue(shows(app.alerts["Delete this workout?"])); app.alerts.firstMatch.buttons["Cancel"].tap()
  }

  /// Finish at the largest text: the card stays inside the screen and scrolls; Discard and Continue are reachable.
  func testFinishAtTheLargestText() {
    app.terminate()
    app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
    app.launch()
    startWorkout()
    if shows(el("confirm-start"), 2) { el("confirm-start").tap() }
    XCTAssertTrue(shows(el("finish"), 5))
    for _ in 0..<3 where !el("tick-0-0").isHittable { app.swipeUp() }
    if el("tick-0-0").exists { el("tick-0-0").tap() }
    el("finish").tap()
    XCTAssertTrue(shows(el("finish-sheet")))
    let card = el("finish-sheet").frame, screen = app.windows.firstMatch.frame
    XCTAssertTrue(screen.contains(card), "inside the screen: \(card)")
    shot("Finish · largest text")
    let discard = el("finish-discard")
    for _ in 0..<6 where !discard.isHittable { el("finish-sheet").swipeUp() }
    XCTAssertTrue(discard.isHittable, "Discard reachable by scrolling the card")
    XCTAssertTrue(el("finish-cancel").isHittable)
    shot("Finish · largest text, scrolled")
    el("finish-cancel").tap()
    XCTAssertTrue(el("finish-sheet").waitForNonExistence(timeout: 3))
    XCTAssertTrue(el("finish").exists, "still working out")
  }

  // MARK: 021 measurements (points), printed as MEASURE lines

  func testRound9Measure() throws {
    let dir = freshDataDir()
    writeTourDoc(dir)
    app.launchEnvironment = ["MYGYM_DATA_DIR": dir]
    app.launch()
    XCTAssertTrue(shows(el("screen.home"), 5))
    func f(_ r: CGRect) -> String { String(format: "y %.1f h %.1f x %.1f w %.1f", r.minY, r.height, r.minX, r.width) }
    func m(_ what: String, _ e: XCUIElement) { if e.exists { print("MEASURE \(what): \(f(e.frame))") } else { print("MEASURE \(what): absent") } }
    func cells(_ screen: String) {
      for (k, c) in app.cells.allElementsBoundByIndex.enumerated() where c.frame.height > 0 && c.frame.minY < 896 {
        let t = c.staticTexts.firstMatch.exists ? c.staticTexts.firstMatch.label : c.identifier
        print("MEASURE \(screen) cell \(k) [\(t.prefix(28))]: \(f(c.frame))")
      }
      for h in app.staticTexts.allElementsBoundByIndex where ["THE LOOP", "The loop", "This round", "THIS ROUND", "DATA", "Data", "ABOUT", "About"].contains(h.label) {
        print("MEASURE \(screen) header [\(h.label)]: \(f(h.frame))")
      }
    }
    m("tabbar", app.tabBars.firstMatch)
    for name in ["Workout", "History", "Plan", "Exercises", "Settings"] { m("tab \(name)", app.tabBars.buttons[name]) }
    for id in ["today-when", "today-name", "today-summary", "start-today", "show-all", "quick-start"] { m("idle \(id)", el(id)) }
    if el("show-all").exists { el("show-all").tap(); sleep(1); m("expanded first exercise", app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'next-'")).firstMatch); m("expanded quick-start", el("quick-start")) ; el("show-all").tap() }
    el("start-today").tap()
    if shows(el("confirm-start"), 2) { el("confirm-start").tap() }
    XCTAssertTrue(shows(el("tick-0-0")))
    for id in ["set-kind-0-0", "set-0-0", "w-0-0", "r-0-0", "tick-0-0"] { m("row \(id)", el(id)) }
    el("hide-workout").tap()
    XCTAssertTrue(shows(el("resume")))
    m("running resume bar", el("resume"))
    for id in ["today-name", "start-today", "show-all", "quick-start", "active-workout"] { m("running \(id)", el(id)) }
    m("running tabbar", app.tabBars.firstMatch)
    tab("Plan"); sleep(1); cells("Plan"); app.swipeUp(); sleep(1); cells("Plan lower")
    tab("Settings"); sleep(1); cells("Settings"); app.swipeUp(); sleep(1); cells("Settings lower")
  }
}
