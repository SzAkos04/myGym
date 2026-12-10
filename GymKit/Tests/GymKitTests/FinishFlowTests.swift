import Foundation
import Testing
@testable import GymKit

/// Finish (docs/audits 015): saved as logged, the source routine updated only when asked, and Discard from Finish.
@MainActor @Suite struct FinishFlowTests {
  static let X: JSON = .string("0025"), Y: JSON = .string("0032"), Z: JSON = .string("0040")
  static let R: JSON = .string("rt"), Q: JSON = .string("rq")
  static let all: Set<String> = ["rt", "rq"]
  static let t0 = Dates.noon("2026-05-28")!.timeIntervalSince1970 * 1000 - 3 * 3_600_000

  static func ex(_ id: JSON, sets: Double = 2, weight: Double = 60, extra: Obj = [:]) -> JSON {
    var o: Obj = ["id": id, "mode": .string("reps"), "sets": .num(sets), "reps": .num(8), "weight": .num(weight), "inc": .num(2.5), "prog": .string("linear")]
    for (k, v) in extra { o[k] = v }
    return .object(o)
  }
  /// Routine R: X (2 sets) then Y (2 sets); routine Q: Z (2 sets).
  static func doc(_ rEx: [JSON] = [ex(X), ex(Y, weight: 40)]) -> Obj {
    ["unit": .string("kg"), "workouts": .array([]), "exWeights": .object([:]), "week": .object([:]), "dayPlan": .object([:]),
     "routines": .array([.object(["id": R, "name": .string("Upper"), "ex": .array(rEx)]),
                         .object(["id": Q, "name": .string("Lower"), "ex": .array([ex(Z, weight: 100)])])])]
  }
  static func begin(_ S: Obj, _ ids: [JSON] = [R]) -> Obj {
    Live.begin(.object(S), routineIds: ids, bw: nil, now: t0, id: "w1", today: Dates.isoOf(Date(timeIntervalSince1970: t0 / 1000)))
  }
  static func running(_ S: Obj, _ A: Obj) -> Obj { var s = S; s["active"] = .object(A); return s }
  static func sets(_ e: JSON?) -> [JSON] { JS.arrayOf(e["sets"]) }
  static func dones(_ e: JSON?) -> [Bool] { sets(e).map { $0["done"] == .bool(true) } }
  static func routine(_ S: Obj, _ id: JSON) -> JSON? { JS.arrayOf(S["routines"]).first { $0["id"] == id } }
  static func name(_ id: JSON) -> String { Today.exerciseName(id) }

  /// The request's session: X gets a third set, X's first set ticked (60 × 9), Y left entirely open.
  static func session(_ S: Obj) -> Obj {
    var A = begin(S)
    A = Live.addSet(A, 0)
    A = Live.setField(A, 0, 0, "r", .num(9))
    A = Live.toggle(A, 0, 0, now: t0 + 60_000).active
    A = Live.setField(A, 1, 0, "w", .num(42.5))      // typed on the open exercise, never ticked
    return A
  }

  // MARK: the save choices

  @Test func thePromptSaysWhatEachSaveDoes() {
    let S = Self.doc()
    let fresh = Self.begin(S)
    #expect(Live.finishPrompt(fresh).choices == [.asLogged, .tickAll])                    // nothing ticked
    #expect(Live.finishPrompt(Self.session(S)).choices == [.asLogged, .tickAll, .dropUnfinished])
    #expect(Live.finishPrompt(Live.markAllSetsDone(Self.session(S))).choices == [.save])
    #expect(Live.finishPrompt(Self.begin(S, [])).choices == [.save])                       // an empty workout
  }

  @Test func finishAsLoggedKeepsEveryExerciseAndSetAsTheyWere() throws {
    let S = Self.doc()
    let A = Self.session(S)
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged))
    let es = JS.arrayOf(f.workout["entries"])
    #expect(es.map { $0["id"] } == [Self.X, Self.Y])                                       // the open exercise stays, in order
    #expect(Self.dones(es[0]) == [true, false, false] && Self.dones(es[1]) == [false, false])
    #expect(Self.sets(es[0])[0]["r"] == .num(9) && Self.sets(es[1])[0]["w"] == .num(42.5))  // typed values kept
    #expect(f.workout["vol"] == .num(60 * 9))                                             // only what was done
    #expect(f.state["exWeights"]?["0032"] == nil)                                         // the open exercise moves nothing
    #expect(f.state["active"] == .null)
    // Previous and progression read only done sets: Y has none in this workout.
    #expect(History.lastEntryFor(.object(f.state), Self.Y) == nil)
    #expect(Progression.sessionsFor(.object(f.state), Self.Y, nil).isEmpty)
  }

  @Test func markAllAndSaveCompletedOnlyKeepTheirMeaning() throws {
    let S = Self.doc()
    let all = try #require(Live.finish(Self.running(S, Self.session(S)), now: Self.t0 + 3_600_000, mode: .tickAll))
    #expect(JS.arrayOf(all.workout["entries"]).map(Self.dones) == [[true, true, true], [true, true]])
    let only = try #require(Live.finish(Self.running(S, Self.session(S)), now: Self.t0 + 3_600_000, mode: .dropUnfinished))
    let es = JS.arrayOf(only.workout["entries"])
    #expect(es.map { $0["id"] } == [Self.X] && Self.dones(es[0]) == [true])
  }

  @Test func nothingTickedStillSavesAsLoggedAndCountsNothing() throws {
    let S = Self.doc()
    let f = try #require(Live.finish(Self.running(S, Self.begin(S)), now: Self.t0 + 600_000, mode: .asLogged))
    #expect(JS.arrayOf(f.workout["entries"]).count == 2)
    #expect(f.workout["vol"] == .num(0) && JS.arrayOf(f.workout["prs"]).isEmpty)
    #expect(JS.objectOf(f.state["exWeights"]).isEmpty)
    #expect(History.workSetsDone(.object(f.workout)) == 0)
  }

  @Test func anOpenTimedRowKeepsTheTimeItHas() throws {
    let S = Self.doc()
    var A = Self.begin(S, [])
    A["entries"] = .array([.object(["id": .string("0464"), "target": .object(["mode": .string("time"), "sec": .num(45)]),
                                    "sets": .array([.object(["sec": .num(20), "planSec": .num(45), "done": .bool(false)])])])])
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 600_000, mode: .asLogged))
    let row = Self.sets(JS.arrayOf(f.workout["entries"]).first)[0]
    #expect(row["sec"] == .num(20) && row["planSec"] == nil && row["done"] == .bool(false))
  }

  @Test func oneLimbDoneKeepsBothAndCreditsThatLimbOnly() throws {
    let S = Self.doc()
    var A = Self.begin(S, [])
    let side: Obj = ["L": .object(["w": .num(20), "r": .num(8), "done": .bool(true)]), "R": .object(["w": .num(17.5), "r": .num(6), "done": .bool(false)])]
    A["entries"] = .array([.object(["id": Self.X, "target": .object(["mode": .string("reps"), "side": .bool(true)]),
                                    "sets": .array([.object(WorkoutModel.syncSideAggregate(.object(["sides": .object(side)])))])])])
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 600_000, mode: .asLogged))
    let row = Self.sets(JS.arrayOf(f.workout["entries"]).first)[0]
    #expect(row["sides"]["R"]["w"] == .num(17.5) && row["sides"]["R"]["done"] == .bool(false) && row["sides"]["L"]["done"] == .bool(true))
    #expect(f.workout["vol"] == .num(20 * 8))
    #expect(Session.bestSetOf(JS.arrayOf(f.workout["entries"]).first)?["w"] == .num(20))
  }

  @Test func historySaysWhichSetsWereNotDone() {
    let open: JSON = .object(["w": .num(60), "r": .num(8), "done": .bool(false)]), done: JSON = .object(["w": .num(60), "r": .num(8), "done": .bool(true)])
    let half: JSON = .object(WorkoutModel.syncSideAggregate(.object(["sides": .object(["L": .object(["w": .num(20), "r": .num(8), "done": .bool(true)]), "R": .object(["w": .num(17.5), "r": .num(6)])])])))
    #expect(History.openMark(done) == nil && History.openMark(open) == "Not done" && History.openMark(half) == "R not done")
  }

  // MARK: updating the source routine

  @Test func theRoutineUpdatePreviewsStructureOnlyAndIsOffUnlessAsked() throws {
    let S = Self.doc()
    var A = Self.session(S)
    A = Live.addExercise(.object(S), A, Self.Z)
    let p = RoutineUpdate.preview(.object(S), A)
    #expect(p.stale.isEmpty)
    let c = try #require(p.changes.first)
    #expect(p.changes.count == 1 && c.rid == Self.R && c.name == "Upper")
    #expect(c.lines == ["\(Self.name(Self.X)): 2 → 3 sets", "+ \(Self.name(Self.Z)), 3 sets"])   // skipped Y stays, no line
    // Not asked: the routine as it was.
    let kept = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged))
    #expect(Self.routine(kept.state, Self.R) == Self.routine(S, Self.R) && kept.routines.isEmpty)
    // Asked: structure changed, setup and progression kept, logged numbers not copied.
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
    let ex = JS.arrayOf(Self.routine(f.state, Self.R)?["ex"])
    #expect(ex.map { $0["id"] } == [Self.X, Self.Y, Self.Z])
    #expect(ex[0]["sets"] == .num(3) && ex[0]["reps"] == .num(8) && ex[0]["weight"] == .num(60) && ex[0]["prog"] == .string("linear") && ex[0]["inc"] == .num(2.5))
    #expect(ex[1] == JS.arrayOf(Self.routine(S, Self.R)?["ex"])[1])                       // skipped, not removed
    #expect(ex[2]["sets"] == .num(3))
    #expect(JS.arrayOf(f.workout["entries"]).count == 3)
    #expect(f.routines.map(\.rid) == [Self.R])
    // The next session has the third set.
    let next = Self.begin(f.state)
    #expect(Self.sets(JS.arrayOf(next["entries"])[0]).count == 3)
  }

  @Test func warmUpsRemovalAndOrderAreStructureToo() throws {
    let S = Self.doc([Self.ex(Self.X, extra: ["warmupSets": .num(1)]), Self.ex(Self.Y, weight: 40), Self.ex(Self.Z, weight: 100)])
    var A = Self.begin(S)
    A = Live.makeWork(A, 0, 0)                                                            // X's warm-up counted as work
    var es = JS.arrayOf(A["entries"])
    es.remove(at: 1)                                                                      // Y taken out of this workout
    es.swapAt(0, 1)                                                                       // Z first
    A["entries"] = .array(es)
    let c = try #require(RoutineUpdate.preview(.object(S), A).changes.first)
    #expect(c.lines == ["\(Self.name(Self.X)): 2 → 3 sets, 1 → 0 warm-ups", "− \(Self.name(Self.Y))", "New order: \(Self.name(Self.Z)), \(Self.name(Self.X))"])
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
    let ex = JS.arrayOf(Self.routine(f.state, Self.R)?["ex"])
    #expect(ex.map { $0["id"] } == [Self.Z, Self.X] && ex[1]["sets"] == .num(3) && ex[1]["warmupSets"] == .num(0))
  }

  @Test func aDuplicateExerciseMapsByItsPlaceInTheRoutine() throws {
    let S = Self.doc([Self.ex(Self.X), Self.ex(Self.Y, weight: 40), Self.ex(Self.X, sets: 1, weight: 50)])
    let A = Live.addSet(Self.begin(S), 2)                                                  // the second X only
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
    let ex = JS.arrayOf(Self.routine(f.state, Self.R)?["ex"])
    #expect(ex.map { $0["sets"] } == [.num(2), .num(2), .num(2)] && ex[2]["weight"] == .num(50))
  }

  @Test func aCombinedSessionGroupsChangesByRoutine() throws {
    let S = Self.doc()
    var A = Live.addSet(Self.begin(S, [Self.R, Self.Q]), 2)                                // Z, Lower's
    A = Live.addExercise(.object(S), A, .string("0464"))                                  // not attributable to one routine
    let p = RoutineUpdate.preview(.object(S), A)
    #expect(p.changes.map(\.rid) == [Self.Q] && p.changes[0].lines == ["\(Self.name(Self.Z)): 2 → 3 sets"])
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
    #expect(Self.routine(f.state, Self.R) == Self.routine(S, Self.R))
    #expect(JS.arrayOf(Self.routine(f.state, Self.Q)?["ex"]).map { $0["sets"] } == [.num(3)])
  }

  @Test func aRoutineChangedOrDeletedSinceTheStartKeepsTheNewerVersion() throws {
    let S = Self.doc()
    let A = Live.addSet(Self.begin(S), 0)
    var edited = S
    var rs = JS.arrayOf(S["routines"])
    var r = JS.objectOf(rs[0]); r["ex"] = .array([Self.ex(Self.Y, sets: 5)]); rs[0] = .object(r)
    edited["routines"] = .array(rs)
    let p = RoutineUpdate.preview(.object(edited), A)
    #expect(p.changes.isEmpty && p.stale == ["Upper"])
    let f = try #require(Live.finish(Self.running(edited, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
    #expect(Self.routine(f.state, Self.R) == .object(r) && JS.arrayOf(f.state["workouts"]).count == 1)
    var gone = S; gone["routines"] = .array([JS.arrayOf(S["routines"])[1]])
    let g = try #require(Live.finish(Self.running(gone, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
    #expect(Self.routine(g.state, Self.R) == nil && JS.arrayOf(g.state["workouts"]).count == 1)
  }

  @Test func freestyleHasNoSourceRoutine() {
    let S = Self.doc()
    let A = Live.addExercise(.object(S), Self.begin(S, []), Self.X)
    #expect(RoutineUpdate.preview(.object(S), A) == RoutineUpdate.Preview(changes: [], stale: []))
  }

  /// The server's copy changed since: the routine operation leaves it; unchanged: it applies.
  @Test func theRoutineOperationAppliesOnlyToTheRoutineItWasMadeFrom() throws {
    let S = Self.doc()
    let f = try #require(Live.finish(Self.running(S, Live.addSet(Self.begin(S), 0)), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
    let op = try #require(f.routines.first).op
    let applied = Sync.replay([op], onto: S)
    #expect(JS.arrayOf(Self.routine(applied, Self.R)?["ex"]).first?["sets"] == .num(3))
    var web = S
    var rs = JS.arrayOf(S["routines"]); var r = JS.objectOf(rs[0]); r["ex"] = .array([Self.ex(Self.Y, sets: 5)]); rs[0] = .object(r)
    web["routines"] = .array(rs)
    #expect(Self.routine(Sync.replay([op], onto: web), Self.R) == .object(r))
  }

  // MARK: 017 — warm-ups past the cap, unreadable stamps, one routine of two

  /// A stored 8 (or 1e100) starts five warm-ups; one counted as work leaves four, and four is what the preview says,
  /// the routine saves and the next workout starts with. Off, the stored number stays as it was.
  @Test func warmUpsPastTheCapAreCountedAsTheSessionStartedThem() throws {
    for stored in [8.0, 1e100] {
      let S = Self.doc([Self.ex(Self.X, extra: ["warmupSets": .num(stored)]), Self.ex(Self.Y, weight: 40)])
      let A = Live.makeWork(Self.begin(S), 0, 0)
      #expect(RoutineUpdate.units(Self.sets(JS.arrayOf(Self.begin(S)["entries"])[0])) == (work: 2, warm: 5))
      let c = try #require(RoutineUpdate.preview(.object(S), A).changes.first)
      #expect(c.lines == ["\(Self.name(Self.X)): 2 → 3 sets, 5 → 4 warm-ups"], "\(stored)")
      let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
      #expect(JS.arrayOf(Self.routine(f.state, Self.R)?["ex"])[0]["warmupSets"] == .num(4))
      let next = RoutineUpdate.units(Self.sets(JS.arrayOf(Self.begin(f.state)["entries"])[0]))
      #expect(next == (work: 3, warm: 4))
      let off = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged))
      #expect(Self.routine(off.state, Self.R) == Self.routine(S, Self.R))
    }
  }

  /// A stamp the document mangled (NaN, 1e100, 2.5, a string, out of range) offers no update and traps on nothing.
  @Test func anUnreadableStampOffersNoUpdate() throws {
    let S = Self.doc()
    for bad: JSON in [.num(.nan), .num(1e100), .num(2.5), .num(-1), .string("0"), .num(7)] {
      for key in ["k", "work", "warm"] {
        var A = Live.addSet(Self.begin(S), 0)
        var es = JS.arrayOf(A["entries"]); var e = JS.objectOf(es[0]); var src = JS.objectOf(e["src"])
        src[key] = bad; e["src"] = .object(src); es[0] = .object(e); A["entries"] = .array(es)
        if key != "k" && bad == .num(7) { continue }   // 7 is a fine count of rows
        #expect(RoutineUpdate.preview(.object(S), A).changes.isEmpty, "\(key) = \(bad)")
        let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: Self.all))
        #expect(f.routines.isEmpty && JS.arrayOf(f.state["workouts"]).count == 1)
      }
    }
  }

  /// R+Q, a set added to each, only R chosen: both edits are in History, only R's routine changes, here and on replay.
  @Test func eachRoutineOfACombinedSessionIsChosenOnItsOwn() throws {
    let S = Self.doc()
    var A = Self.begin(S, [Self.R, Self.Q])
    A = Live.addSet(A, 0)                                                                 // X, Upper's
    A = Live.addSet(A, 2)                                                                 // Z, Lower's
    #expect(RoutineUpdate.preview(.object(S), A).changes.map(\.rid) == [Self.R, Self.Q])
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: ["rt"]))
    #expect(JS.arrayOf(f.workout["entries"]).map { Self.sets($0).count } == [3, 2, 3])
    #expect(JS.arrayOf(Self.routine(f.state, Self.R)?["ex"]).map { $0["sets"] } == [.num(3), .num(2)])
    #expect(Self.routine(f.state, Self.Q) == Self.routine(S, Self.Q))
    let replayed = Sync.replay(f.routines.map(\.op), onto: S)
    #expect(f.routines.map(\.rid) == [Self.R] && Self.routine(replayed, Self.Q) == Self.routine(S, Self.Q))
    #expect(JS.arrayOf(Self.routine(replayed, Self.R)?["ex"]).first?["sets"] == .num(3))
    // Nothing chosen (the default): neither changes.
    let none = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged))
    #expect(none.routines.isEmpty && none.state["routines"] == S["routines"])
  }

  // MARK: the store: once only, and Discard

  static func store(_ w: World, _ S: Obj, _ A: Obj) -> GymStore {
    let s = w.open()
    var d = S
    d["active"] = .object(A)
    d["queue"] = .object(["ids": .array([Self.R, Self.Q]), "since": .num(Self.t0 - 1000), "startsOn": .string("2026-05-28"), "label": .string(""), "rotationId": .string("rot")])
    d["rotation"] = .object(["id": .string("rot"), "sequence": .array([Self.R, Self.Q]), "label": .string("")])
    s.commit(d); s.flush()
    return s
  }

  @Test func aRepeatedFinishSavesOnceAndUpdatesOnce() {
    let w = World()
    let S = Self.doc()
    let s = Self.store(w, S, Live.addSet(Self.begin(S), 0))
    s.finish(.asLogged, updateRoutines: Self.all)
    let after = s.doc.raw
    s.finish(.asLogged, updateRoutines: Self.all)
    s.finish(.tickAll)
    s.retrySave(); s.flush()
    #expect(s.doc.workouts.count == 1)
    #expect(s.doc.raw["routines"] == after["routines"] && s.doc.raw["queue"] == after["queue"])
    #expect(JS.arrayOf(Self.routine(s.doc.raw, Self.R)?["ex"]).first?["sets"] == .num(3))
    let reopened = w.open()
    #expect(reopened.active == nil && reopened.doc.workouts.count == 1)
  }

  /// Audit 021: a write that fails, Finish tapped again, then Try again twice: still one workout, one routine update and
  /// one step of the rotation, on disk after a restart too.
  @Test func aFailedThenRetriedFinishSavesUpdatesAndAdvancesOnce() {
    let w = World()
    let S = Self.doc()
    let s = Self.store(w, S, Live.addSet(Self.begin(S), 0))
    let before = s.doc.raw
    w.disk.failWrites = ["state.json"]
    s.finish(.asLogged, updateRoutines: Self.all)
    s.flush()
    #expect(s.finishSave == .failed)
    let after = s.doc.raw
    // The round counts the workouts saved since it began (its queue changes only when a round ends): one workout is
    // one step, so the queue is the same and the workout count below is the rotation's step.
    #expect(after["routines"] != before["routines"] && after["queue"] == before["queue"])
    #expect(Rotation.queueRemaining(.object(after)) == [Self.Q], "one step: R done, Q left")
    s.finish(.asLogged, updateRoutines: Self.all)   // a second tap on Finish while it was failing
    s.retrySave(); s.flush()                          // still failing
    #expect(s.finishSave == .failed)
    w.disk.failWrites = []
    s.retrySave(); s.retrySave(); s.flush()
    #expect(s.finishSave == .saved)
    #expect(s.doc.workouts.count == 1)
    #expect(s.doc.raw["routines"] == after["routines"] && s.doc.raw["queue"] == after["queue"])
    #expect(JS.arrayOf(Self.routine(s.doc.raw, Self.R)?["ex"]).first?["sets"] == .num(3))
    let reopened = w.open()
    #expect(reopened.active == nil && reopened.doc.workouts.count == 1)
    #expect(reopened.doc.raw["queue"] == after["queue"] && reopened.doc.raw["routines"] == after["routines"])
    #expect(Rotation.queueRemaining(.object(reopened.doc.raw)) == [Self.Q])
  }

  @Test func discardLeavesHistoryRoutineAndRotationAsTheyWere() {
    let w = World()
    let S = Self.doc()
    let s = Self.store(w, S, Live.addSet(Self.session(S), 0))
    let before = s.doc.raw
    s.rest = GymStore.Rest(ends: Date().addingTimeInterval(60), total: 60)
    s.discard(); s.flush()
    #expect(s.active == nil && s.rest == nil && s.summary == nil)
    for k in ["workouts", "routines", "queue", "rotation", "exWeights", "dayPlan"] { #expect(s.doc.raw[k] == before[k], "\(k)") }
    let reopened = w.open()
    #expect(reopened.active == nil && reopened.doc.workouts.isEmpty)
    #expect(reopened.doc.raw["routines"] == before["routines"] && reopened.doc.raw["queue"] == before["queue"])
  }
}

/// 017 #5: a set made a warm-up loses its effort (warm-ups carry none): the menus ask first, naming what goes.
@Suite struct WarmupEffortTests {
  static let work: JSON = .object(["w": .num(60), "r": .num(8), "done": .bool(true), "rir": .num(0), "failure": .bool(true)])
  static let other: JSON = .object(["w": .num(60), "r": .num(8)])

  @Test func whatAWarmUpWouldDropIsNamedAndAnswerless() {
    #expect(History.effortLostAsWarmup(Self.work) == ["RIR 0", "failure"])
    #expect(History.effortLostAsWarmup(.object(["w": .num(60), "r": .num(8), "rpe": .num(9.5)])) == ["RPE 9.5"])
    let sides: JSON = .object(["w": .num(20), "r": .num(8), "sides": .object(["L": .object(["w": .num(20), "r": .num(8), "rir": .num(1)]),
                                                                            "R": .object(["w": .num(20), "r": .num(7), "rpe": .num(9)])])])
    #expect(History.effortLostAsWarmup(sides) == ["L RIR 1", "R RPE 9"])
    #expect(History.effortLostAsWarmup(Self.other).isEmpty)
  }

  /// Why it asks: there and back, the effort is gone (and the weight, reps and tick kept).
  @Test func thereAndBackTheEffortIsGone() {
    let warm = History.makeWarmupAt([Self.work, Self.other], 0)
    #expect(WorkoutModel.isWarmupRow(warm[0]) && warm[0]["rir"] == nil && warm[0]["failure"] == nil)
    let back = History.makeWorkAt(warm, 0)
    #expect(back[0]["w"] == .num(60) && back[0]["r"] == .num(8) && back[0]["done"] == .bool(true))
    #expect(History.effortLostAsWarmup(back[0]).isEmpty)
  }
}

/// The template preview: what Start builds, before anything starts.
@MainActor @Suite struct TemplatePreviewTests {
  @Test func thePreviewIsWhatStartingBuilds() {
    let S = FinishFlowTests.doc([FinishFlowTests.ex(FinishFlowTests.X, sets: 3, extra: ["warmupSets": .num(8)]),
                                 .object(["id": .string("0464"), "mode": .string("time"), "sets": .num(2), "sec": .num(30), "side": .bool(true)])])
    let items = Today.routinePreview(.object(S), FinishFlowTests.R, unit: "kg")
    let started = JS.arrayOf(FinishFlowTests.begin(S)["entries"])
    #expect(items.count == started.count && items.map(\.name) == started.map { Today.exerciseName($0["id"]) })
    #expect(zip(items, started).allSatisfy { p in RoutineUpdate.units(JS.arrayOf(p.1["sets"])) == (work: p.0.work, warm: p.0.warm) })
    #expect(items[0].line == "5 warm-ups · 3 sets × 8 @ 60 kg")
    #expect(items[1].line == "2 sets × \(History.fmtSec(.num(30))) each side", "\(items[1].line)")
    #expect(S["active"] == nil)   // previewing starts nothing
  }
}
