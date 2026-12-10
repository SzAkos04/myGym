import Foundation
import Testing
@testable import GymKit

/// The December review (docs/audits): each finding reproduced here first.
@MainActor @Suite struct ReviewFixTests {
  typealias S = ScriptedServer

  private static func running(_ w: World) -> GymStore {
    let s = w.open()
    s.commit(["workouts": .array([]), "routines": .array([]), "active": DemoData.active]); s.flush()
    return s
  }
  private func J(_ s: String) -> JSON { try! JSON(data: Data(s.utf8)) }
  private static func workouts(_ s: GymStore) -> Int { s.doc.workouts.count }

  // MARK: P1 — the summary says Saved only when the finished workout is on disk

  @Test func p1_aFinishThatCouldNotBeWrittenIsNotSavedAndCanBeRetried() {
    let w = World()
    let s = Self.running(w)
    w.disk.failWrites = ["state.json"]
    s.finish()
    #expect(s.finishSave == .pending)
    s.flush()
    #expect(s.finishSave == .failed)
    #expect(s.summary != nil && Self.workouts(s) == 1)        // the result is still here, in memory
    let restarted = w.open()                                   // what a restart would find now
    #expect(restarted.active != nil && Self.workouts(restarted) == 0)
    w.disk.failWrites = []
    s.retrySave()
    #expect(s.finishSave == .saved)
    let again = w.open()
    #expect(again.active == nil && Self.workouts(again) == 1)
  }

  @Test func p1_aFinishWrittenIsSaved() {
    let w = World()
    let s = Self.running(w)
    s.finish()
    #expect(s.finishSave == .pending)
    s.flush()
    #expect(s.finishSave == .saved)
    #expect(Self.workouts(w.open()) == 1)
  }

  @Test func p1_aRetryThatFailsAgainStaysFailedAndWritesNothingTwice() {
    let w = World()
    let s = Self.running(w)
    w.disk.failWrites = ["state.json"]
    s.finish(); s.flush()
    s.retrySave()
    #expect(s.finishSave == .failed)
    w.disk.failWrites = []
    s.retrySave(); s.retrySave()
    #expect(s.finishSave == .saved && Self.workouts(w.open()) == 1)
  }

  @Test func p1_savingDoesNotWaitForTheServer() async throws {
    let w = World()
    w.server.setDoc(S.A, ["workouts": .array([]), "routines": .array([]), "rev": .num(1)])
    let s = try await w.paired(S.A)
    s.commit(s.doc.raw.merging(["active": DemoData.active]) { $1 }); s.flush()
    w.server.down = true
    s.finish(); s.flush()
    #expect(s.finishSave == .saved && s.waiting >= 1)
  }

  // MARK: P2 — rest extension

  @Test func p2_plusThirtyOnARunningRestExtendsItsDeadline() {
    let s = World().open()
    let now = Date(timeIntervalSince1970: 1_000_000)
    s.rest = GymStore.Rest(ends: now.addingTimeInterval(20), total: 90)
    s.addRest(30, now: now)
    #expect(s.rest == GymStore.Rest(ends: now.addingTimeInterval(50), total: 120))
    #expect(s.rest?.left(at: now) == 50)
  }

  @Test func p2_plusThirtyAfterTheRestIsOverRunsFromNow() {
    let s = World().open()
    let now = Date(timeIntervalSince1970: 1_000_000)
    s.rest = GymStore.Rest(ends: now.addingTimeInterval(-45), total: 90)
    s.addRest(30, now: now)
    #expect(s.rest == GymStore.Rest(ends: now.addingTimeInterval(30), total: 30))
    #expect(s.rest?.left(at: now) == 30)   // what the panel shows and when the notification fires
  }

  // MARK: P2 — backup import validates before it asks, and export is written only when asked

  nonisolated private static let notJSON = Data("{not json".utf8)
  nonisolated private static let array = Data("[1,2,3]".utf8)
  nonisolated private static let valid = Data(#"{"workouts":[],"routines":[{"id":"b","name":"From backup","ex":[]}],"unit":"kg"}"#.utf8)

  @Test(arguments: [notJSON, array])
  func p2_aFileThatIsNotABackupIsRefusedBeforeTheReplaceQuestion(_ data: Data) async {
    let w = World()
    let s = w.open()
    s.commit(["workouts": .array([DemoData.workout("mine")]), "routines": .array([])]); s.flush()
    #expect(throws: Backup.Failure.notABackup) { try s.importBackup(data) }
    #expect(throws: Backup.Failure.notABackup) { try s.importBackup(data, replace: true) }
    #expect(s.doc.workouts.count == 1 && w.open().doc.workouts.count == 1)
  }

  @Test func p2_aValidBackupOverDataAsksThenReplaces() throws {
    let w = World()
    let s = w.open()
    s.commit(["workouts": .array([DemoData.workout("mine")]), "routines": .array([])]); s.flush()
    #expect(throws: GymStore.ProfileError.notEmpty) { try s.importBackup(Self.valid) }
    #expect(s.doc.workouts.count == 1)                         // the question cancelled: nothing changed
    try s.importBackup(Self.valid, replace: true); s.flush()
    #expect(w.open().routines.map { JS.string($0["name"]) } == ["From backup"])
  }

  @Test func p2_anExportThatCannotBeWrittenThrowsAndCanBeRetried() throws {
    let w = World()
    let s = w.open()
    s.commit(["workouts": .array([DemoData.workout("mine")]), "routines": .array([])]); s.flush()
    w.disk.failWrites = ["mygym-backup"]
    #expect(throws: (any Error).self) { try s.backupFile() }
    w.disk.failWrites = []
    let url = try s.backupFile()
    #expect(try Backup.read(Data(contentsOf: url)).workouts.count == 1)
  }

  // MARK: P2 — set numbers in History are the live workout's

  @Test func p2_setNumbersCountWarmupsAndWorkSetsApart() {
    let warm = J(#"{"w":20,"r":10,"done":true,"warmup":true}"#), work = J(#"{"w":60,"r":8,"done":true}"#)
    #expect((0..<3).map { WorkoutModel.setNumber([warm, work, work], $0) } == ["W1", "1", "2"])
    #expect((0..<4).map { WorkoutModel.setNumber([warm, warm, work, work], $0) } == ["W1", "W2", "1", "2"])
    let l = J(#"{"sec":30,"side":"L","done":true}"#), r = J(#"{"sec":30,"side":"R","done":true}"#)
    #expect((0..<4).map { WorkoutModel.setNumber([l, r, l, r], $0) } == ["1", "1", "2", "2"])
  }

  // MARK: P3 — actions match what they do

  @Test func p3_theLastSetOfAnExerciseCannotBeDeleted() {
    func a(_ sets: [JSON]) -> Obj { ["entries": .array([.object(["id": .string("0025"), "sets": .array(sets)])])] }
    let one = J(#"{"w":60,"r":8}"#)
    #expect(!Live.canRemoveSet(a([one]), 0, 0))
    #expect(Live.canRemoveSet(a([one, one]), 0, 1))
    let l = J(#"{"sec":30,"side":"L"}"#), r = J(#"{"sec":30,"side":"R"}"#)
    #expect(!Live.canRemoveSet(a([l, r]), 0, 0) && !Live.canRemoveSet(a([l, r]), 0, 1))
    #expect(Live.canRemoveSet(a([l, r, l, r]), 0, 3))
  }

  @Test func p3_theFinishQuestionMatchesWhatCanBeDone() {
    func a(_ sets: [JSON]) -> Obj { ["entries": .array(sets.isEmpty ? [] : [.object(["id": .string("0025"), "sets": .array(sets)])])] }
    let open = J(#"{"w":60,"r":8}"#), done = J(#"{"w":60,"r":8,"done":true}"#)
    let empty = Live.finishPrompt(a([]))
    #expect(empty.choices == [.save] && !empty.message.contains("ticked"))
    let none = Live.finishPrompt(a([open, open]))
    #expect(none.choices == [.asLogged, .tickAll] && none.title == "Nothing ticked yet")   // 015: as logged works with no ticks
    let partial = Live.finishPrompt(a([done, open]))
    #expect(partial.choices == [.asLogged, .tickAll, .dropUnfinished] && partial.title == "1 set still open")
    let all = Live.finishPrompt(a([done, done]))
    #expect(all.choices == [.save] && all.message == "Every set is ticked.")
  }

  @Test func p3_deletingARoutineKeepsTheOtherRoutineOnASharedDay() {
    let S = J(#"{"routines":[{"id":"A"},{"id":"B"}],"week":{"2":["A","B"],"4":"A"}}"#)
    let ops = Plan.deleteRoutineOps(S, "A")
    #expect(ops.contains(Sync.setKeyOp("week", "2", .array([.string("B")]))))
    #expect(ops.contains(Sync.setKeyOp("week", "4", nil)))
  }

  // MARK: A1 — a set count the app cannot hold is read as the most it can, never trapped on

  private static func cfg(_ sets: JSON?) -> JSON {
    var o: Obj = ["id": .string("0025"), "reps": .num(8), "mode": .string("reps")]
    if let sets { o["sets"] = sets }
    return .object(o)
  }

  @Test func a1_setCountsReadSafely() {
    #expect(RoutineDraft.workingSets(Self.cfg(.num(3))) == 3)
    #expect(RoutineDraft.workingSets(Self.cfg(.num(25))) == 25, "a count above the editor's 20 written before it existed stays")
    #expect(RoutineDraft.workingSets(Self.cfg(nil)) == 1)
    #expect(RoutineDraft.workingSets(Self.cfg(.num(-4))) == 1)
    #expect(RoutineDraft.workingSets(Self.cfg(.string("x"))) == 1)
    #expect(RoutineDraft.workingSets(Self.cfg(.num(1e100))) == History.maxRows)
    #expect(History.buildSets(nil, Self.cfg(.num(1e100))).count == History.maxRows)
    #expect(History.buildSets(nil, Self.cfg(.num(25))).count == 25)
    var timed = JS.objectOf(Self.cfg(.num(1e100))); timed["mode"] = .string("time"); timed["side"] = .bool(true)
    #expect(History.isPerSide(.object(timed)), "the production key: isPerSide reads `side`")
    #expect(History.buildSets(nil, .object(timed)).count == History.maxRows)
    #expect(History.durationMins(.object(["start": .num(0), "end": .num(1e100)])) > 0)
    #expect(History.durationMins(.object(["start": .num(0), "end": .num(90 * 60000)])) == 90)
    _ = History.fmtSec(.num(1e100))   // a duration too big to hold does not trap either
  }

  @Test func a1_numbersTooBigForAnIntAreWrittenNotTrappedOn() {
    _ = Today.num(1e100); _ = Today.num(.infinity); _ = Today.num(-1e30)
    _ = JS.string(.num(1e20)); _ = JS.string(.num(-1e19))
    #expect(Today.num(62.5) == "62.5" && Today.num(60) == "60" && JS.string(.num(60)) == "60")
    let s = World().open()
    let routine: JSON = .object(["id": .string("R"), "ex": .array([Self.cfg(.num(1e100))])])
    #expect(s.nextLine(Self.cfg(.num(1e100)), routine: routine).contains("\(History.maxRows) ×"))
  }

  @Test func a1_theEditorKeepsAnOlderCountAboveItsLimitButAddsNoMore() {
    var r: Obj = ["id": .string("A"), "ex": .array([Self.cfg(.num(25)), Self.cfg(.num(1e100))])]
    RoutineDraft.setSets(&r, 0, 24)
    #expect(JS.arrayOf(r["ex"])[0]["sets"] == .num(24), "minus from 25 is 24, not 20")
    RoutineDraft.setSets(&r, 1, History.maxRows - 1)
    #expect(JS.arrayOf(r["ex"])[1]["sets"] == .num(Double(History.maxRows - 1)))
    var fresh: Obj = ["id": .string("B"), "ex": .array([Self.cfg(.num(20))])]
    RoutineDraft.setSets(&fresh, 0, 21)
    #expect(JS.arrayOf(fresh["ex"])[0]["sets"] == .num(20), "the editor itself adds up to 20")
  }

  @Test func a1_aWorkoutStartsFromAnAbsurdCount() throws {
    let w = World()
    let s = w.open()
    let routine: JSON = .object(["id": .string("R"), "name": .string("R"), "ex": .array([Self.cfg(.num(1e100))])])
    try s.importBackup(Data(JSON.object(["workouts": .array([]), "routines": .array([routine])]).data()))
    s.start([.string("R")])
    #expect(JS.arrayOf(JS.arrayOf(s.active?["entries"]).first?["sets"]).count == History.maxRows)
  }

  // MARK: A2 — the finish is acknowledged only by a save that holds it and succeeded

  @Test func a2_aSnapshotBetweenAnEarlierSuccessAndTheFailedFinishNeverSaysSaved() {
    let l = SaveLedger()
    let edit = l.next(), finish = l.next()
    l.done(edit, ok: true)
    let between = l.snapshot                       // what a callback for the edit reads before the finish is written
    #expect(GymStore.finishState(ticket: finish, between) == nil)
    l.done(finish, ok: false)
    #expect(GymStore.finishState(ticket: finish, l.snapshot) == .failed)
    #expect(GymStore.finishState(ticket: finish, between) != .saved)
    let later = l.next(); l.done(later, ok: true)  // a later save holding the finished workout
    #expect(GymStore.finishState(ticket: finish, l.snapshot) == .saved)
  }

  @Test func a2_delayedCallbacksAfterAFailedFinishWriteNeverShowSaved() async {
    let w = World()
    let s = Self.running(w)
    var raw = s.doc.raw; raw["restSec"] = .num(120)
    s.commit(raw)                                  // an edit, written fine; its callback waits for the main actor
    s.saveQueue.sync {}
    w.disk.failWrites = ["state.json"]
    s.finish()                                     // the finish's write fails
    s.saveQueue.sync {}
    var seen: [GymStore.SaveState?] = [s.finishSave]
    for _ in 0..<10 { await Task.yield(); seen.append(s.finishSave) }   // the delayed callbacks run now
    #expect(!seen.contains(.saved), "seen: \(seen)")
    #expect(s.finishSave == .failed)
    #expect(Self.workouts(w.open()) == 0 && w.open().active != nil, "on disk: still the running workout")
    s.retrySave()                                  // still failing
    #expect(s.finishSave == .failed)
    w.disk.failWrites = []
    s.retrySave()
    #expect(s.finishSave == .saved)
    let restarted = w.open()
    #expect(Self.workouts(restarted) == 1 && restarted.active == nil, "exactly one workout after retry and restart")
    restarted.flush()
    #expect(Self.workouts(w.open()) == 1)
  }

  // MARK: A3 — a saved workout's detail keeps the effort it was logged with

  @Test func a3_theDetailLineKeepsFailureAndEffortWithTheExactLoad() {
    let en = Locale(identifier: "en_US"), hu = Locale(identifier: "hu_HU")
    let reps: JSON = .object(["id": .string("0025"), "mode": .string("reps")])
    let set = J(#"{"w":102.25,"r":8,"done":true,"failure":true,"rir":0}"#)
    func detail(_ row: JSON, _ cfg: JSON, _ l: Locale) -> String { History.previousText(row, cfg, unit: "kg", speedUnit: "kmh", locale: l, effort: true) }
    #expect(detail(set, reps, en) == "102.25 kg × 8 F (RIR 0)")
    #expect(detail(set, reps, hu) == "102,25 kg × 8 F (RIR 0)")
    #expect(History.previousText(set, reps, unit: "kg", speedUnit: "kmh", locale: en) == "102.25 kg × 8", "Previous stays compact")
    let rpe = J(#"{"w":60,"r":5,"done":true,"rpe":8.5}"#)
    #expect(detail(rpe, reps, hu) == "60 kg × 5 (RPE 8,5)")
    let side = J(#"{"done":true,"sides":{"L":{"w":20,"r":8,"done":true,"rir":2},"R":{"w":20,"r":7,"done":true,"rpe":9.5}},"w":20,"r":7}"#)
    #expect(detail(side, reps, en) == "L 20 kg × 8 (RIR 2) · R 20 kg × 7 (RPE 9.5)")
    let drop = J(#"{"w":100,"r":8,"done":true,"type":"dropset","drops":[{"w":80,"r":6}]}"#)
    #expect(detail(drop, reps, en) == "100×8 ↘ 80×6")
    let pause = J(#"{"w":60,"r":12,"done":true,"type":"restpause","clusters":[{"r":3},{"r":2}]}"#)
    #expect(detail(pause, reps, en) == "60×7+3+2")
    let timed: JSON = .object(["id": .string("0025"), "mode": .string("time")])
    #expect(detail(J(#"{"sec":45,"done":true,"failure":true}"#), timed, en) == "0:45 F")
    let cardio: JSON = .object(["id": .string("0025"), "mode": .string("cardio")])
    #expect(detail(J(#"{"min":20,"speed":8,"done":true}"#), cardio, en) == "20 min @ 8 km/h")
  }

  // MARK: A4 — the staged export stays readable until its replacement is written

  @Test func a4_aFailedExportLeavesTheLastOneReadable() throws {
    let w = World()
    let s = w.open()
    s.commit(["workouts": .array([DemoData.workout("first")]), "routines": .array([])]); s.flush()
    let first = try s.backupFile(today: "2026-12-09")
    let firstData = try Data(contentsOf: first)
    s.commit(["workouts": .array([DemoData.workout("first"), DemoData.workout("second")]), "routines": .array([])]); s.flush()
    w.disk.failWrites = ["mygym-backup"]
    #expect(throws: (any Error).self) { try s.backupFile(today: "2026-12-09") }      // same file name
    #expect(try Data(contentsOf: first) == firstData)
    #expect(throws: (any Error).self) { try s.backupFile(today: "2026-12-10") }      // another day's name
    #expect(try Data(contentsOf: first) == firstData)
    w.disk.failWrites = []
    let second = try s.backupFile(today: "2026-12-10")                              // the retry
    #expect(try Backup.read(Data(contentsOf: second)).workouts.count == 2)
    #expect(!FileManager.default.fileExists(atPath: first.path), "only the newest export is kept")
    #expect(try FileManager.default.contentsOfDirectory(atPath: second.deletingLastPathComponent().path) == [second.lastPathComponent])
  }

  // MARK: A5 — History's volume uses the phone's decimal mark, as its loads do

  @Test func a5_volumeIsLocalizedAndKeepsItsUnitAndRounding() {
    let en = Locale(identifier: "en_US"), hu = Locale(identifier: "hu_HU")
    #expect(Stats.volumeText(3210, unit: "kg", locale: en) == "3.2 t")
    #expect(Stats.volumeText(3210, unit: "kg", locale: hu) == "3,2 t")
    #expect(Stats.volumeText(12_345, unit: "lb", locale: en) == "12.3 k lb")
    #expect(Stats.volumeText(12_345, unit: "lb", locale: hu) == "12,3 k lb")
    #expect(Stats.volumeText(3000, unit: "kg", locale: hu) == "3 t")
    #expect(Stats.volumeText(1000, unit: "lb") == "1 k lb", "no locale: the app's English, as before")
  }

  // MARK: A1, round 3 — a timed per-side count is counted in pairs, the same from Home to the started workout

  private static func timedPerSide(_ sets: JSON?) -> JSON {
    var o: Obj = ["id": .string("0715"), "mode": .string("time"), "side": .bool(true), "sec": .num(30)]
    if let sets { o["sets"] = sets }
    return .object(o)
  }

  /// (requested, logical sets shown and started): the row bound is 100, so at most 50 left/right pairs.
  @Test(arguments: [(2.0, 2), (25, 25), (50, 50), (51, 50), (60, 50), (1e100, 50), (2.5, 3)])
  func a1_timedPerSideSetsAreCompletePairsWithinTheRowBound(_ requested: Double, _ pairs: Int) {
    let cfg = Self.timedPerSide(.num(requested))
    #expect(History.isPerSide(cfg))
    let routine: JSON = .object(["id": .string("R"), "ex": .array([cfg])])
    let s = World().open()
    #expect(RoutineDraft.workingSets(cfg) == pairs, "Home and the editor")
    #expect(History.storedBeyondRows(cfg) == (requested > 50), "the editor says when the saved count is more than a workout holds")
    #expect(s.nextLine(cfg, routine: routine).hasPrefix("\(pairs) ×"), "the expanded prescription: \(s.nextLine(cfg, routine: routine))")
    let rows = JS.arrayOf(Session.buildPlannedEntry(s.S, cfg, routine)["sets"]).map { JS.string($0["side"]) }
    #expect(rows.filter { $0 == "L" }.count == pairs && rows.filter { $0 == "R" }.count == pairs, "\(rows.count) rows")
    #expect(rows == Array(repeating: ["L", "R"], count: pairs).flatMap { $0 }, "L, R, L, R…: no side without its pair")
    #expect(rows.count <= History.maxRows)
  }

  @Test func a1_ordinaryCountsAboveTheEditorLimitStillStart() {
    let routine: JSON = .object(["id": .string("R"), "ex": .array([Self.cfg(.num(25))])])
    let s = World().open()
    #expect(RoutineDraft.workingSets(Self.cfg(.num(25))) == 25)
    #expect(Session.buildPlannedEntry(s.S, Self.cfg(.num(25)), routine)["sets"]?.array?.count == 25)
    #expect(RoutineDraft.workingSets(Self.timedPerSide(nil)) == 1)
    #expect(JS.arrayOf(Session.buildPlannedEntry(s.S, Self.timedPerSide(nil), routine)["sets"]).map { JS.string($0["side"]) } == ["L", "R"])
  }

  @Test func a1_startingLeavesTheStoredCountAsItWas() throws {
    let s = World().open()
    let routine: JSON = .object(["id": .string("R"), "name": .string("R"), "ex": .array([Self.timedPerSide(.num(51))])])
    try s.importBackup(Data(JSON.object(["workouts": .array([]), "routines": .array([routine])]).data()))
    _ = s.nextLine(Self.timedPerSide(.num(51)), routine: routine)
    s.start([.string("R")])
    #expect(JS.arrayOf(s.routines.first?["ex"]).first?["sets"] == .num(51))
    #expect(JS.arrayOf(JS.arrayOf(s.active?["entries"]).first?["sets"]).count == 100)
  }

  // MARK: 009 — a per-side strength set is typed per side, in its row

  private static let hu = Locale(identifier: "hu_HU"), en = Locale(identifier: "en_US")
  private static func side(_ l: (w: Double, r: Double, done: Bool), _ r: (w: Double, r: Double, done: Bool)) -> JSON {
    var row = WorkoutModel.makeSideSet(.object(["w": .num(0), "r": .num(0)]))
    for (k, v) in [("L", l), ("R", r)] {
      row = WorkoutModel.setSideField(.object(row), k, "w", .num(v.w))
      row = WorkoutModel.setSideField(.object(row), k, "r", .num(v.r))
      if v.done { row = WorkoutModel.toggleSide(.object(row), k) }
    }
    return .object(row)
  }
  private static let perSide: JSON = .object(["id": .string("0025"), "mode": .string("reps"), "side": .bool(true), "reps": .num(8)])

  @Test func b2_theRowsOwnShapePicksItsLayout() {
    let plain: JSON = .object(["w": .num(60), "r": .num(8), "done": .bool(false)])
    #expect(Live.rowLayout(Self.cfg(.num(3)), plain) == .single)
    #expect(Live.rowLayout(Self.perSide, Self.side((15, 4, false), (15, 4, false))) == .sides)
    // "Unilateral" in the name is not a per-side set: the row decides.
    #expect(Today.exerciseName(.string("4838")).lowercased().contains("unilateral"))
    #expect(Live.rowLayout(.object(["id": .string("4838"), "mode": .string("reps")]), plain) == .single)
    // A drop on one side only (the editor adds them to both), a drop set, a timed side: their own editors.
    var dropped = JS.objectOf(Self.side((15, 4, false), (15, 4, false)))
    var l = JS.objectOf(dropped["sides"]?["L"]); l["type"] = .string("dropset"); l["drops"] = .array([.object(["w": .num(10), "r": .num(4)])])
    var sides = JS.objectOf(dropped["sides"]); sides["L"] = .object(l); dropped["sides"] = .object(sides)
    #expect(Live.rowLayout(Self.perSide, .object(dropped)) == .panel)
    #expect(Live.rowLayout(Self.cfg(.num(3)), .object(["w": .num(60), "r": .num(8), "type": .string("dropset"), "drops": .array([.object(["w": .num(50), "r": .num(4)])])])) == .drops)
    #expect(Live.rowLayout(Self.timedPerSide(.num(2)), .object(["sec": .num(30), "side": .string("L")])) == .panel)
  }

  @Test func b2_eachSideKeepsWhatWasTypedOnItAndATickedSideStaysTicked() {
    let warm: JSON = .object(["w": .num(10), "r": .num(10), "warmup": .bool(true), "done": .bool(false)])
    var A: Obj = ["entries": .array([.object(["id": .string("0025"), "target": Self.perSide, "sets": .array([warm, Self.side((15, 4, false), (15, 4, false))])])])]
    func at(_ s: String, _ k: String) -> JSON? { JS.arrayOf(JS.arrayOf(A["entries"])[0]["sets"])[1]["sides"][s][k] }
    // Right first, then left: the right keeps its own numbers.
    A = Live.setSideField(A, 0, 1, "R", "w", .num(17.5)); A = Live.setSideField(A, 0, 1, "R", "r", .num(6))
    A = Live.setSideField(A, 0, 1, "L", "w", .num(20)); A = Live.setSideField(A, 0, 1, "L", "r", .num(8))
    #expect(at("R", "w") == .num(17.5) && at("R", "r") == .num(6))
    #expect(at("L", "w") == .num(20) && at("L", "r") == .num(8))
    // Ticks are per side; a ticked right side corrected stays ticked, the left untouched.
    A = Live.toggle(A, 0, 1, side: "R", now: 1).active
    #expect(at("R", "done") == .bool(true) && at("L", "done") == .bool(false))
    A = Live.setSideField(A, 0, 1, "R", "r", .num(7))
    #expect(at("R", "r") == .num(7) && at("R", "done") == .bool(true))
    #expect(at("L", "w") == .num(20) && at("L", "r") == .num(8))
    A = Live.toggle(A, 0, 1, side: "L", now: 2).active
    #expect(at("L", "done") == .bool(true) && JS.arrayOf(JS.arrayOf(A["entries"])[0]["sets"])[1]["done"] == .bool(true))
    // An untouched right side (the same numbers as the left) still follows the left, as on the web.
    var B: Obj = ["entries": .array([.object(["id": .string("0025"), "target": Self.perSide, "sets": .array([Self.side((15, 4, false), (15, 4, false))])])])]
    B = Live.setSideField(B, 0, 0, "L", "w", .num(2)); B = Live.setSideField(B, 0, 0, "L", "w", .num(20))
    #expect(JS.arrayOf(JS.arrayOf(B["entries"])[0]["sets"])[0]["sides"]["R"]["w"] == .num(20))
  }

  @Test func b2_previousIsWrittenBesideEachSide() {
    let done = Self.side((20, 8, true), (17.5, 6, true))
    let zero = Self.side((0, 8, true), (12, 5, false))
    let warm: JSON = .object(["w": .num(10), "r": .num(10), "warmup": .bool(true), "done": .bool(true)])
    let S: JSON = .object(["unit": .string("kg"), "workouts": .array([.object(["id": .string("w1"), "start": .num(1_000_000),
      "entries": .array([.object(["id": .string("0025"), "target": Self.perSide, "sets": .array([warm, done, zero])])])])])])
    let today: JSON = .object(["id": .string("0025"), "target": Self.perSide, "sets": .array([warm, Self.side((15, 4, false), (15, 4, false)), Self.side((15, 4, false), (15, 4, false)), Self.side((15, 4, false), (15, 4, false))])])
    let en = History.previousSideLabels(S, today, active: nil, locale: Self.en)
    #expect(en.count == 4)
    #expect(en[1].l == "20 kg × 8" && en[1].r == "17.5 kg × 6")
    #expect(en[2].l == "0 kg × 8" && en[2].r == nil, "zero is a number; a side not done is no history")
    #expect(en[3].l == nil && en[3].r == nil)
    #expect(History.previousSideLabels(S, today, active: nil, locale: Self.hu)[1].r == "17,5 kg × 6")
  }

  // MARK: 011 — a cyclic split: the next routine with no weekday, advancing once per finished workout

  private static let day: Double = 86_400_000
  private static let A: JSON = .string("ant"), P: JSON = .string("post")
  private static func cycleDoc() -> Obj {
    let ex: JSON = .array([.object(["id": .string("0025"), "mode": .string("reps"), "sets": .num(1), "reps": .num(8), "weight": .num(40)])])
    return ["routines": .array([.object(["id": A, "name": .string("Anterior"), "ex": ex]), .object(["id": P, "name": .string("Posterior"), "ex": ex])]),
            "week": .object([:]), "dayPlan": .object([:]), "workouts": .array([])]
  }
  private static func iso(_ ms: Double) -> String { Dates.isoOf(Date(timeIntervalSince1970: ms / 1000)) }
  /// A whole workout of `ids` started and saved at `now` (ticked), through Live as the store does it.
  private static func trained(_ s: Obj, _ ids: [JSON], _ now: Double) -> Obj {
    var o = s
    o["active"] = .object(Live.markAllSetsDone(Live.begin(.object(s), routineIds: ids, bw: nil, now: now, id: "w\(Int(now))", today: iso(now))))
    return Live.finish(o, now: now)!.state
  }

  @Test func c1_aCycleWithNoWeekdaysPutsItsNextRoutineOnHomeAndAdvancesOncePerWorkout() {
    let t0 = Date(timeIntervalSince1970: 1_780_000_000).timeIntervalSince1970 * 1000
    var s = Sync.replay([Sync.rotationOp("choose", today: Self.iso(t0), now: t0),
                         Sync.rotationOp("save", ids: [Self.A, Self.P], label: .string(""), today: Self.iso(t0), now: t0, newId: "cyc")], onto: Self.cycleDoc())
    #expect(Rotation.scheduleModeOf(.object(s)) == "rotation")
    #expect(Today.routineIds(.object(s), Self.iso(t0)) == [Self.A], "next on Home without a weekday")
    // Started and discarded: nothing logged, still Anterior.
    var running = s; running["active"] = .object(Live.begin(.object(s), routineIds: [Self.A], bw: nil, now: t0, id: "x", today: Self.iso(t0)))
    running["active"] = .null
    #expect(Today.routineIds(.object(running), Self.iso(t0)) == [Self.A])
    // Anterior done; days later Posterior is next.
    s = Self.trained(s, [Self.A], t0 + 3_600_000)
    let later = t0 + 4 * Self.day
    #expect(Today.routineIds(.object(s), Self.iso(later)) == [Self.P])
    #expect(Today.upNext(.object(s), Self.iso(later)) == Self.P)
    var rest = s; rest["dayPlan"] = .object([Self.iso(later): .string("rest")])
    #expect(Today.upNext(.object(rest), Self.iso(later)) == nil, "a date made a rest day stays one")
    // Posterior done: the next pass starts the day after, from Anterior; Home names it before then.
    s = Self.trained(s, [Self.P], later + 3_600_000)
    #expect(Today.routineIds(.object(s), Self.iso(later)) == [], "one pass a day")
    #expect(Today.upNext(.object(s), Self.iso(later)) == Self.A)
    #expect(Today.routineIds(.object(s), Self.iso(later + Self.day)) == [Self.A])
    #expect(JS.arrayOf(s["workouts"]).count == 2)
    // Reordered (by id): Posterior first in the loop, the pass keeps what is done.
    let renamed = Sync.replay([Sync.patchOp("routines", key: "ant", set: ["name": .string("Front")])], onto: s)
    #expect(Today.upNext(.object(renamed), Self.iso(later)) == Self.A, "renaming keeps its place")
    let reordered = Sync.replay([Sync.rotationOp("save", ids: [Self.P, Self.A], label: .string(""), today: Self.iso(later), now: later + 7_200_000)], onto: s)
    #expect(Rotation.rotationIds(.object(reordered)) == [Self.P, Self.A])
    // Back to the week: the weekdays it had are there again, and no pass runs.
    var weekly = s; weekly["week"] = .object(["1": .array([Self.P])])
    let back = Sync.replay([Sync.rotationOp("fixedWeek", today: Self.iso(later), now: later)], onto: weekly)
    #expect(Rotation.scheduleModeOf(.object(back)) == "week" && back["week"] == weekly["week"] && back["queue"] == .null)
    #expect(Today.upNext(.object(back), Self.iso(later)) == nil)
  }

  @Test func c1_aSaveThatIsRetriedRecordsOneWorkoutAndAdvancesOnce() {
    let w = World()
    let s = w.open()
    let today = Dates.todayISO(), now = Date().timeIntervalSince1970 * 1000
    s.commit(Self.cycleDoc()); s.flush()
    s.apply([Sync.rotationOp("choose", today: today, now: now), Sync.rotationOp("save", ids: [Self.A, Self.P], label: .string(""), today: today, now: now, newId: "cyc")])
    s.start([Self.A])
    w.disk.failWrites = ["state.json"]
    s.finish(.tickAll); s.flush()
    #expect(s.finishSave == .failed)
    s.retrySave(); s.flush()
    #expect(s.finishSave == .failed)
    w.disk.failWrites = []
    s.retrySave(); s.flush()
    #expect(s.finishSave == .saved)
    let back = w.open()
    #expect(back.doc.workouts.count == 1)
    #expect(Rotation.queueDone(back.S) == [Self.A] && Today.routineIds(back.S, today) == [Self.P])
  }

  // MARK: 013 — the live pass is what Plan shows, and a coach's queue stays the coach's

  private static let C: JSON = .string("cee")
  /// 08:00 on a day here, so a few hours of workouts stay on that day.
  private static let morning = Dates.noon("2026-05-28")!.timeIntervalSince1970 * 1000 - 4 * 3_600_000
  private static func abc() -> Obj {
    var d = Self.cycleDoc()
    var r = JS.arrayOf(d["routines"])
    r.append(.object(["id": Self.C, "name": .string("Core"), "ex": JS.arrayOf(d["routines"])[0]["ex"] ?? .array([])]))
    d["routines"] = .array(r)
    return d
  }
  private static func external(saved: Bool, t0: Double) -> Obj {
    var d = Self.abc()
    if saved { d["rotation"] = .object(["id": .string("mine"), "sequence": .array([Self.A, Self.P]), "label": .string("")]) }
    d["queue"] = .object(["ids": .array([Self.C, Self.P]), "since": .num(t0), "startsOn": .string(Self.iso(t0)), "label": .string("Coach W1"), "rotationId": .string("coach")])
    d["dayPlan"] = .object([Self.iso(t0 + 2 * Self.day): Self.P])   // Posterior pinned to a later day
    d["scheduleMode"] = .string("rotation")
    return d
  }

  @Test func e1_anExternalQueueIsShownAsItRunsAndNoOrdinaryEditTakesIt() {
    let t0 = Self.morning, today = Self.iso(t0)
    var s = Self.external(saved: true, t0: t0)
    s = Self.trained(s, [Self.C], t0 + 3_600_000)
    #expect(Rotation.ownership(.object(s)) == .external)
    #expect(Rotation.loopIds(.object(s)) == [Self.C, Self.P], "the live pass, not the saved A/B")
    #expect(Rotation.queueView(.object(s), today)!.items.map(\.state) == ["done", "pinned"])
    #expect(Rotation.adoptionReplacesOwn(.object(s)))
    // Every ordinary edit is refused on replay: queue, pins and the saved loop stay as they were.
    for op in [Sync.rotationOp("save", ids: [Self.C, Self.P, Self.A], label: .string(""), today: today, now: t0, newId: "x"),
               Sync.rotationOp("choose", today: today, now: t0), Sync.rotationOp("newPass", today: today, now: t0),
               Sync.rotationOp("stop", today: today, now: t0), Sync.rotationOp("empty", today: today, now: t0)] {
      let after = Sync.replay([op], onto: s)
      #expect(after["queue"] == s["queue"] && after["rotation"] == s["rotation"] && after["dayPlan"] == s["dayPlan"], "\(op["action"]!)")
    }
    // Adopting, said so: the same pass, now this app's; progress and the pin kept.
    let adopted = Sync.replay([Sync.rotationOp("save", ids: Rotation.loopIds(.object(s)), label: .string(""), today: today, now: t0 + 7_200_000, newId: "x", adopt: true)], onto: s)
    #expect(Rotation.ownership(.object(adopted)) == .managed)
    #expect(adopted["rotation"]["sequence"] == .array([Self.C, Self.P]) && adopted["rotation"]["id"] == .string("mine"))
    #expect(adopted["queue"]["since"] == s["queue"]["since"] && adopted["dayPlan"] == s["dayPlan"])
    #expect(Rotation.queueDone(.object(adopted)) == [Self.C])
  }

  @Test func e1_aQueueWithNoSavedLoopAndOneThatCannotBeRead() {
    let t0 = Self.morning, today = Self.iso(t0)
    let s = Self.external(saved: false, t0: t0)
    #expect(Rotation.ownership(.object(s)) == .external && !Rotation.adoptionReplacesOwn(.object(s)))
    #expect(Rotation.loopIds(.object(s)) == [Self.C, Self.P])
    let adopted = Sync.replay([Sync.rotationOp("save", ids: [Self.C, Self.P], label: .string(""), today: today, now: t0, newId: "new", adopt: true)], onto: s)
    #expect(adopted["rotation"]["id"] == .string("new") && Rotation.ownership(.object(adopted)) == .managed)
    // Unreadable (ids not a list): no pass, no ownership, nothing started over it; discarding it is the way out.
    var bad = Self.abc(); bad["queue"] = .object(["ids": .string("C,B")]); bad["scheduleMode"] = .string("rotation")
    bad["rotation"] = .object(["id": .string("mine"), "sequence": .array([Self.A, Self.P]), "label": .string("")])
    #expect(Rotation.queueRecovery(.object(bad)) && Rotation.ownership(.object(bad)) == .none)
    #expect(Rotation.loopIds(.object(bad)) == [Self.A, Self.P])
    #expect(Sync.replay([Sync.rotationOp("choose", today: today, now: t0)], onto: bad)["queue"] == bad["queue"])
    let gone = Sync.replay([Sync.rotationOp("discard", today: today, now: t0, pass: bad["queue"])], onto: bad)
    #expect(gone["queue"] == .null && gone["scheduleMode"] == .string("week") && gone["rotation"] == bad["rotation"])
  }

  // MARK: 017 — an adoption takes the pass it was confirmed for; an unreadable queue waits for its own discard

  /// The coach's C/P shown and confirmed; a newer A/C arrives before the adoption is replayed. A/C, its pin and the
  /// saved loop stay. Replayed twice onto C/P it adopts once. One from before passes were named takes only a pass with
  /// the sessions it adopted.
  @Test func e3_anAdoptionTakesOnlyThePassThatWasConfirmed() {
    let t0 = Self.morning, today = Self.iso(t0)
    let s = Self.external(saved: true, t0: t0)
    let shown = Sync.passIdentity(.object(s))
    let adopt = Sync.rotationOp("save", ids: [Self.C, Self.P], label: .string(""), today: today, now: t0 + 60_000, newId: "x", adopt: true, pass: shown)
    var newer = s
    newer["queue"] = .object(["ids": .array([Self.A, Self.C]), "since": .num(t0 + 30_000), "startsOn": .string(today), "label": .string("Coach W2"), "rotationId": .string("coach")])
    newer["dayPlan"] = .object([Self.iso(t0 + Self.day): Self.A])
    let after = Sync.replay([adopt], onto: newer)
    #expect(after["queue"] == newer["queue"] && after["dayPlan"] == newer["dayPlan"] && after["rotation"] == newer["rotation"])
    #expect(Rotation.ownership(.object(after)) == .external)
    // The coach re-sent the same sessions as a new week: a different pass, not adopted either.
    var resent = s; var q = JS.objectOf(s["queue"]); q["since"] = .num(t0 + 30_000); resent["queue"] = .object(q)
    #expect(Sync.replay([adopt], onto: resent) == resent)
    // The pass it was made for: adopted, and a retry changes nothing more.
    let once = Sync.replay([adopt], onto: s)
    #expect(Rotation.ownership(.object(once)) == .managed && once["dayPlan"] == s["dayPlan"])
    #expect(Sync.replay([adopt, adopt], onto: s) == once && Sync.replay([adopt], onto: once) == once)
    // Legacy, no pass named: the same sessions are adopted, other ones are not.
    let legacy = Sync.rotationOp("save", ids: [Self.C, Self.P], label: .string(""), today: today, now: t0 + 60_000, newId: "x", adopt: true)
    #expect(Rotation.ownership(.object(Sync.replay([legacy], onto: s))) == .managed)
    #expect(Sync.replay([legacy], onto: newer) == newer)
  }

  /// Ids stored as the string "C,B": no save, restart, stop, empty, choice or week takes the queue; a discard made
  /// for another queue (or for none) neither. Workouts still replay; the discard made for this queue removes it.
  @Test func e3_anUnreadableQueueIsKeptUntilItsOwnDiscard() {
    let t0 = Self.morning, today = Self.iso(t0)
    var bad = Self.abc(); bad["queue"] = .object(["ids": .string("C,B"), "label": .string("Coach")]); bad["scheduleMode"] = .string("rotation")
    bad["rotation"] = .object(["id": .string("mine"), "sequence": .array([Self.A, Self.P]), "label": .string("")])
    let ops = [Sync.rotationOp("save", ids: [Self.A, Self.P], label: .string(""), today: today, now: t0 - 86_400_000, newId: "mine"),
               Sync.rotationOp("save", ids: [Self.C], label: .string(""), today: today, now: t0, newId: "x", adopt: true),
               Sync.rotationOp("newPass", today: today, now: t0), Sync.rotationOp("stop", today: today, now: t0),
               Sync.rotationOp("empty", today: today, now: t0), Sync.rotationOp("choose", today: today, now: t0),
               Sync.rotationOp("fixedWeek", today: today, now: t0), Sync.rotationOp("discard", today: today, now: t0),
               Sync.rotationOp("discard", today: today, now: t0, pass: .object(["ids": .string("A,B")]))]
    for op in ops {
      let after = Sync.replay([op], onto: bad)
      #expect(after["queue"] == bad["queue"] && after["rotation"] == bad["rotation"] && after["scheduleMode"] == bad["scheduleMode"], "\(op["action"]!)")
    }
    let w: Obj = ["id": .string("w9"), "d": .string(today), "start": .num(t0), "end": .num(t0 + 3_600_000), "entries": .array([])]
    let withWorkout = Sync.replay(ops + [Sync.finishedOp(workout: w, exWeightsBefore: [:], exWeightsAfter: [:])], onto: bad)
    #expect(JS.arrayOf(withWorkout["workouts"]).count == JS.arrayOf(bad["workouts"]).count + 1 && withWorkout["queue"] == bad["queue"])
    let gone = Sync.replay([Sync.rotationOp("discard", today: today, now: t0, pass: bad["queue"])], onto: bad)
    #expect(gone["queue"] == .null && gone["rotation"] == bad["rotation"])
  }

  // MARK: 013 — a round on Home: what is next, how far, the boundary

  private static func managedABC(_ t0: Double) -> Obj {
    Sync.replay([Sync.rotationOp("choose", today: Self.iso(t0), now: t0),
                 Sync.rotationOp("save", ids: [Self.A, Self.P, Self.C], label: .string(""), today: Self.iso(t0), now: t0, newId: "mine")], onto: Self.abc())
  }

  @Test func e2_aRoundShowsItsProgressAndAnyUnfinishedRoutineCanGoNext() {
    let t0 = Self.morning, today = Self.iso(t0)
    var s = Self.managedABC(t0)
    #expect(Today.startCard(.object(s), today) == Today.StartCard(ids: [Self.A], kind: .cycle))
    // Core trained out of order: it is done, Anterior stays next.
    s = Self.trained(s, [Self.C], t0 + 3_600_000)
    let v = Rotation.queueView(.object(s), today)!
    #expect(v.items.map(\.state) == ["next", "later", "done"] && v.items.count - v.remaining.count == 1)
    #expect(Rotation.roundStatus(.object(s), today) == .today("Anterior"))
    // Reordered and relaunched (replayed from the log): what is done stays done.
    let ops = [Sync.rotationOp("save", ids: [Self.C, Self.P, Self.A], label: .string(""), today: today, now: t0 + 7_200_000)]
    let reordered = Sync.replay(ops, onto: s)
    #expect(Rotation.queueView(.object(reordered), today)!.items.map(\.state) == ["done", "next", "later"])
    #expect(Sync.replay(ops, onto: s) == reordered, "the same log gives the same document")
    // Weekdays are kept, and leaving asks nothing of them.
    var withWeek = reordered; withWeek["week"] = .object(["3": .array([Self.P])])
    let week = Sync.replay([Sync.rotationOp("fixedWeek", today: today, now: t0)], onto: withWeek)
    #expect(week["week"] == withWeek["week"] && week["queue"] == .null && week["rotation"]["sequence"] == .array([Self.C, Self.P, Self.A]))
  }

  @Test func e2_theRoundBoundaryWaitsADayAndAnEarlyStartCountsForTheNewRound() {
    let t0 = Self.morning, d0 = Self.iso(t0), d1 = Self.iso(t0 + Self.day)
    var s = Self.managedABC(t0)
    for (k, id) in [Self.A, Self.P, Self.C].enumerated() { s = Self.trained(s, [id], t0 + Double(k + 1) * 3_600_000) }
    // The last of the round just saved: the next round starts tomorrow, nothing is scheduled today.
    #expect(Rotation.queueView(.object(s), d0)!.waiting && Rotation.queueView(.object(s), d0)!.startsOn == d1)
    #expect(Rotation.roundStatus(.object(s), d0) == .waiting(d1))
    #expect(Today.routineIds(.object(s), d0) == [])
    #expect(Today.startCard(.object(s), d0) == Today.StartCard(ids: [Self.A], kind: .waiting(d1)))
    // On its first day it is today's.
    #expect(Today.startCard(.object(s), d1) == Today.StartCard(ids: [Self.A], kind: .cycle) && Rotation.roundStatus(.object(s), d1) == .today("Anterior"))
    // A rest day there stays one.
    var rest = s; rest["dayPlan"] = .object([d1: .string("rest")])
    #expect(Today.startCard(.object(rest), d1) == nil && Today.routineIds(.object(rest), d1) == [])
    // Started early (still the day before): it counts for the new round, which then waits for Posterior.
    let early = Self.trained(s, [Self.A], t0 + 6 * 3_600_000)
    #expect(Rotation.queueDone(.object(early)) == [Self.A])
    #expect(Today.startCard(.object(early), d1) == Today.StartCard(ids: [Self.P], kind: .cycle))
  }

  @Test func e2_theLastRoutineCanBeTakenOutAndCyclicStaysChosen() {
    let t0 = Self.morning, today = Self.iso(t0)
    var s = Self.managedABC(t0); s["week"] = .object(["2": .array([Self.A])])
    let empty = Sync.replay([Sync.rotationOp("empty", today: today, now: t0)], onto: s)
    #expect(empty["queue"] == .null && empty["rotation"]["sequence"] == .array([]) && empty["rotation"]["id"] == .string("mine"))
    #expect(Rotation.scheduleModeOf(.object(empty)) == "rotation" && empty["week"] == s["week"])
    #expect(Rotation.loopIds(.object(empty)) == [] && Today.startCard(.object(empty), today) == nil)
  }

  @Test func e2_aSavedLoopStaysAcrossARelaunch() {
    let w = World()
    let s = w.open()
    let today = Dates.todayISO(), now = Date().timeIntervalSince1970 * 1000
    s.commit(Self.abc()); s.flush()
    s.apply([Sync.rotationOp("choose", today: today, now: now), Sync.rotationOp("save", ids: [Self.P, Self.A], label: .string(""), today: today, now: now, newId: "mine")])
    s.flush()
    let back = w.open()
    #expect(Rotation.loopIds(back.S) == [Self.P, Self.A] && Rotation.ownership(back.S) == .managed)
  }

  // MARK: 013 — the set number's actions, as the web's set menu

  private static func entryWith(_ cfg: JSON, _ rows: [JSON]) -> Obj { ["entries": .array([.object(["id": cfg["id"] ?? .null, "target": cfg, "sets": .array(rows)])])] }
  private static func rows(_ A: Obj) -> [JSON] { JS.arrayOf(JS.arrayOf(A["entries"])[0]["sets"]) }
  private static func numbers(_ A: Obj) -> [String] { let r = rows(A); return r.indices.map { WorkoutModel.setNumber(r, $0) } }
  private static func set(_ w: Double, _ r: Double, _ done: Bool = false) -> JSON { .object(["w": .num(w), "r": .num(r), "done": .bool(done)]) }
  private static let S0: JSON = .object(["unit": .string("kg")])

  @Test func f1_theMenuOffersOnlyWhatTheSetCanDoAndTheEditsKeepToIt() {
    let cfg = Self.cfg(.num(3))
    var A = Self.entryWith(cfg, [Self.set(60, 8), Self.set(60, 7, true), Self.set(60, 6)])
    #expect(Live.setActions(A, 0, 0) == [.makeWarmup, .addDrop])
    A = Live.makeWarmup(A, 0, 0)
    #expect(Self.numbers(A) == ["W1", "1", "2"] && Self.rows(A).count == 3 && Self.rows(A)[0]["r"] == .num(8))
    #expect(Live.setActions(A, 0, 0) == [.makeWork])
    A = Live.makeWork(A, 0, 0)
    #expect(Self.numbers(A) == ["1", "2", "3"])
    // One working set: it cannot become a warm-up, by the menu or the edit.
    let one = Self.entryWith(cfg, [.object(["w": .num(20), "r": .num(10), "warmup": .bool(true)]), Self.set(60, 8)])
    #expect(Live.setActions(one, 0, 1) == [.addDrop])
    #expect(Live.makeWarmup(one, 0, 1) == one)
    // A timed set with its time: nothing offered, nothing changed.
    let timedCfg: JSON = .object(["id": .string("0715"), "mode": .string("time"), "sec": .num(30), "sets": .num(2)])
    let timed = Self.entryWith(timedCfg, [.object(["t": .num(42), "done": .bool(true)]), .object(["t": .num(30)])])
    #expect(Live.setActions(timed, 0, 0) == [] && Live.makeWarmup(timed, 0, 0) == timed)
    // A timed L/R pair, a rest-pause set: nothing.
    let pair = Self.entryWith(Self.timedPerSide(.num(1)), History.buildSets(nil, Self.timedPerSide(.num(1))))
    #expect(Live.setActions(pair, 0, 0) == [] && Live.setActions(pair, 0, 1) == [])
    let rp = Self.entryWith(cfg, [.object(["w": .num(60), "r": .num(12), "type": .string("restpause"), "clusters": .array([.object(["r": .num(4), "restSec": .num(15)])])]), Self.set(60, 8)])
    #expect(Live.setActions(rp, 0, 0) == [])
    // A warm-up on a per-side exercise without sides stays a warm-up.
    let oldWarm = Self.entryWith(Self.perSide, [.object(["w": .num(10), "r": .num(10), "warmup": .bool(true)]), Self.side((20, 8, false), (17.5, 6, false))])
    #expect(Live.setActions(oldWarm, 0, 0) == [] && Live.setActions(oldWarm, 0, 1) == [.addDrop], "its one working set stays one")
  }

  @Test func f1_addDropAppendsAStageFromTheLastOnTheEquipmentsGrid() {
    var A = Self.entryWith(Self.cfg(.num(2)), [Self.set(60, 8, true), Self.set(60, 8)])
    A = Live.addDrop(A, 0, 0, S: Self.S0)
    A = Live.addDrop(A, 0, 0, S: Self.S0)
    let r = Self.rows(A)[0]
    #expect(WorkoutModel.dropsOf(r).map { $0["w"] } == [.num(47.5), .num(37.5)] && r["w"] == .num(60) && r["done"] == .bool(true))
    #expect(Live.setActions(A, 0, 0) == [.addDrop], "a drop set is not a warm-up candidate")
    // The planned drop percentage wins over 20%.
    var planned = JS.objectOf(Self.cfg(.num(1))); planned["intensifier"] = .object(["type": .string("dropset"), "pct": .num(30)])
    let P = Live.addDrop(Self.entryWith(.object(planned), [Self.set(60, 8)]), 0, 0, S: Self.S0)
    #expect(WorkoutModel.dropsOf(Self.rows(P)[0]).first?["w"] == .num(42.5))
    // A stage removed; the last one gone, a normal set again.
    A = Live.removeDropStage(A, 0, 0, 1); A = Live.removeDropStage(A, 0, 0, 0)
    #expect(WorkoutModel.setType(Self.rows(A)[0]) == "straight" && Self.rows(A)[0]["drops"] == nil)
  }

  @Test func f1_aPerSideSetDropsEachLimbFromItsOwnLoad() {
    var A = Self.entryWith(Self.perSide, [Self.side((30, 8, true), (17.5, 6, false)), Self.side((30, 8, false), (17.5, 6, false))])
    #expect(Live.setActions(A, 0, 0) == [.makeWarmup, .addDrop])
    A = Live.addDrop(A, 0, 0, S: Self.S0)
    var r = Self.rows(A)[0]
    #expect(WorkoutModel.dropsOf(r["sides"]["L"]) == [.object(["w": .num(25), "r": .num(8)])])
    #expect(WorkoutModel.dropsOf(r["sides"]["R"]) == [.object(["w": .num(15), "r": .num(6)])])
    #expect(Live.rowLayout(Self.perSide, r) == .sides, "typed under each limb, not in a panel")
    // One limb's stage edited: the other limb, the loads, reps and ticks stay.
    A = Live.setSideDropField(A, 0, 0, "R", 0, "w", .num(12.5))
    r = Self.rows(A)[0]
    #expect(WorkoutModel.dropsOf(r["sides"]["R"]).first?["w"] == .num(12.5) && WorkoutModel.dropsOf(r["sides"]["L"]).first?["w"] == .num(25))
    #expect(r["sides"]["L"]["w"] == .num(30) && r["sides"]["R"]["w"] == .num(17.5) && r["sides"]["L"]["done"] == .bool(true) && r["sides"]["R"]["done"] == .bool(false))
    // Again: one more stage each, from each limb's last.
    A = Live.addDrop(A, 0, 0, S: Self.S0)
    r = Self.rows(A)[0]
    #expect(WorkoutModel.dropsOf(r["sides"]["L"]).map { $0["w"] } == [.num(25), .num(20)])
    #expect(WorkoutModel.dropsOf(r["sides"]["R"]).map { $0["w"] } == [.num(12.5), .num(10)])
    A = Live.removeDropStage(A, 0, 0, 1)
    #expect(WorkoutModel.dropsOf(Self.rows(A)[0]["sides"]["R"]).count == 1 && WorkoutModel.dropsOf(Self.rows(A)[0]["sides"]["L"]).count == 1)
    // Saved, and the next session's Previous for each limb.
    var S: Obj = ["workouts": .array([]), "active": .object(Live.markAllSetsDone(A.merging(["start": .num(1_780_000_000_000), "name": .string("x")]) { a, _ in a }))]
    S = Live.finish(S, now: 1_780_000_600_000)!.state
    let saved = JS.arrayOf(JS.arrayOf(JS.arrayOf(S["workouts"])[0]["entries"])[0]["sets"])[0]
    #expect(WorkoutModel.dropsOf(saved["sides"]["R"]).first?["w"] == .num(12.5))
    let next: JSON = .object(["id": .string("0025"), "target": Self.perSide, "sets": .array([Self.side((0, 0, false), (0, 0, false))])])
    let prev = History.previousSideLabels(.object(S), next, active: nil, locale: Labels.posix).first!
    #expect(prev.l == "30 kg × 8 ↘ 25×8" && prev.r == "17.5 kg × 6 ↘ 12.5×6", "\(prev)")
  }

  @Test func f1_warmUpsStayOutOfBestSetsAndProgression() {
    var A = Self.entryWith(Self.cfg(.num(3)), [Self.set(200, 3, true), Self.set(60, 8, true), Self.set(60, 8, true)])
    A = Live.makeWarmup(A, 0, 0)
    let entry = JS.arrayOf(A["entries"])[0]
    #expect(Session.bestSetOf(entry).map { JS.number($0["w"]) } == 60, "the 200 kg warm-up is not the best set")
    var S: Obj = ["workouts": .array([]), "active": .object(A.merging(["start": .num(1_780_000_000_000), "name": .string("x")]) { a, _ in a })]
    S = Live.finish(S, now: 1_780_000_600_000)!.state
    #expect(S["exWeights"]["0025"]["w"] == .num(60), "the next weight comes from the work sets")
  }
}
