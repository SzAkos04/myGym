import Foundation
import Testing
@testable import GymKit

/// Finish (docs/audits 015): saved as logged, the source routine updated only when asked, and Discard from Finish.
@MainActor @Suite struct FinishFlowTests {
  static let X: JSON = .string("0025"), Y: JSON = .string("0032"), Z: JSON = .string("0040")
  static let R: JSON = .string("rt"), Q: JSON = .string("rq")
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
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: true))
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
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: true))
    let ex = JS.arrayOf(Self.routine(f.state, Self.R)?["ex"])
    #expect(ex.map { $0["id"] } == [Self.Z, Self.X] && ex[1]["sets"] == .num(3) && ex[1]["warmupSets"] == .num(0))
  }

  @Test func aDuplicateExerciseMapsByItsPlaceInTheRoutine() throws {
    let S = Self.doc([Self.ex(Self.X), Self.ex(Self.Y, weight: 40), Self.ex(Self.X, sets: 1, weight: 50)])
    let A = Live.addSet(Self.begin(S), 2)                                                  // the second X only
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: true))
    let ex = JS.arrayOf(Self.routine(f.state, Self.R)?["ex"])
    #expect(ex.map { $0["sets"] } == [.num(2), .num(2), .num(2)] && ex[2]["weight"] == .num(50))
  }

  @Test func aCombinedSessionGroupsChangesByRoutine() throws {
    let S = Self.doc()
    var A = Live.addSet(Self.begin(S, [Self.R, Self.Q]), 2)                                // Z, Lower's
    A = Live.addExercise(.object(S), A, .string("0464"))                                  // not attributable to one routine
    let p = RoutineUpdate.preview(.object(S), A)
    #expect(p.changes.map(\.rid) == [Self.Q] && p.changes[0].lines == ["\(Self.name(Self.Z)): 2 → 3 sets"])
    let f = try #require(Live.finish(Self.running(S, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: true))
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
    let f = try #require(Live.finish(Self.running(edited, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: true))
    #expect(Self.routine(f.state, Self.R) == .object(r) && JS.arrayOf(f.state["workouts"]).count == 1)
    var gone = S; gone["routines"] = .array([JS.arrayOf(S["routines"])[1]])
    let g = try #require(Live.finish(Self.running(gone, A), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: true))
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
    let f = try #require(Live.finish(Self.running(S, Live.addSet(Self.begin(S), 0)), now: Self.t0 + 3_600_000, mode: .asLogged, updateRoutines: true))
    let op = try #require(f.routines.first).op
    let applied = Sync.replay([op], onto: S)
    #expect(JS.arrayOf(Self.routine(applied, Self.R)?["ex"]).first?["sets"] == .num(3))
    var web = S
    var rs = JS.arrayOf(S["routines"]); var r = JS.objectOf(rs[0]); r["ex"] = .array([Self.ex(Self.Y, sets: 5)]); rs[0] = .object(r)
    web["routines"] = .array(rs)
    #expect(Self.routine(Sync.replay([op], onto: web), Self.R) == .object(r))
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
    s.finish(.asLogged, updateRoutines: true)
    let after = s.doc.raw
    s.finish(.asLogged, updateRoutines: true)
    s.finish(.tickAll)
    s.retrySave(); s.flush()
    #expect(s.doc.workouts.count == 1)
    #expect(s.doc.raw["routines"] == after["routines"] && s.doc.raw["queue"] == after["queue"])
    #expect(JS.arrayOf(Self.routine(s.doc.raw, Self.R)?["ex"]).first?["sets"] == .num(3))
    let reopened = w.open()
    #expect(reopened.active == nil && reopened.doc.workouts.count == 1)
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
