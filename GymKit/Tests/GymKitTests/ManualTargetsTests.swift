import Foundation
import Testing
@testable import GymKit

/// Targets are manual (audit 021): nothing adds weight or reps. A routine that used to earn an increase every
/// session (linear, 2.5 kg) is finished twice in full and started again: the preview, Home's line and the workout's
/// rows all say the routine's own numbers, or with "start from last time" last time's sets, and Previous stays.
@MainActor @Suite struct ManualTargetsTests {
  static let X: JSON = .string("0025"), SIDE: JSON = .string("0294"), R: JSON = .string("rt")
  static let day: Double = 86_400_000
  static let t0 = Dates.noon("2026-05-28")!.timeIntervalSince1970 * 1000 - 3 * 3_600_000

  /// Bench 3 × 5 @ 60 under the old linear policy (+2.5 kg a session), plus a per-side exercise 2 × 8 @ 20.
  static func doc(startFrom: String? = nil, prog: String = "linear") -> Obj {
    let bench: JSON = .object(["id": X, "mode": .string("reps"), "sets": .num(3), "reps": .num(5), "weight": .num(60),
                               "inc": .num(2.5), "prog": .string(prog), "repsMin": .num(3)])
    let side: JSON = .object(["id": SIDE, "mode": .string("reps"), "sets": .num(2), "reps": .num(16), "weight": .num(20), "side": .bool(true)])
    var S: Obj = ["unit": .string("kg"), "workouts": .array([]), "exWeights": .object([:]), "week": .object([:]), "dayPlan": .object([:]),
                  "routines": .array([.object(["id": R, "name": .string("Upper"), "ex": .array([bench, side]), "prog": .string(prog)])])]
    if let startFrom { S["startFrom"] = .string(startFrom) }
    return S
  }
  static func begin(_ S: Obj, at t: Double) -> Obj {
    Live.begin(.object(S), routineIds: [R], bw: nil, now: t, id: "w\(Int(t))", today: Dates.isoOf(Date(timeIntervalSince1970: t / 1000)))
  }
  static func finish(_ S: Obj, _ A: Obj, at t: Double) -> Obj {
    var s = S; s["active"] = .object(A)
    return Live.finish(s, now: t + 3_600_000, mode: .asLogged)!.state
  }
  /// Two full sessions, as planned, a day apart: what the old policy turned into 65 kg.
  static func twice(_ S: Obj) -> Obj {
    var s = S
    for k in 0..<2 { let t = t0 + Double(k) * day; s = finish(s, Live.markAllSetsDone(begin(s, at: t)), at: t) }
    return s
  }
  static func work(_ e: JSON?) -> [JSON] { JS.arrayOf(e["sets"]).filter { !WorkoutModel.isWarmupRow($0) } }
  static func entries(_ S: Obj) -> [JSON] { Session.buildCombinedEntries(.object(S), .array([R])).entries }

  @Test func aRoutineThatUsedToGoUpStartsAtItsOwnNumbers() {
    let S = Self.twice(Self.doc())
    #expect(JS.arrayOf(S["workouts"]).count == 2)
    let bench = Self.entries(S)[0]
    #expect(Self.work(bench).map { $0["w"] } == [.num(60), .num(60), .num(60)], "no +2.5 kg")
    #expect(Self.work(bench).map { $0["r"] } == [.num(5), .num(5), .num(5)])
    // The started workout, the preview and Home's expanded line agree.
    let A = Self.begin(S, at: Self.t0 + 3 * Self.day)
    #expect(Self.work(JS.arrayOf(A["entries"]).first).map { $0["w"] } == [.num(60), .num(60), .num(60)])
    #expect(Today.routinePreview(.object(S), Self.R, unit: "kg")[0].line == "3 sets × 5 @ 60 kg")
    let f = Today.firstWork(bench)
    #expect(f.w == 60 && f.r == 5)
    // Previous still shows last time's same set.
    #expect(History.previousLabels(.object(S), bench, active: nil).compactMap { $0 } == ["60 kg × 5", "60 kg × 5", "60 kg × 5"])
  }

  @Test func everyOldPolicyIsReadAsManual() {
    for prog in ["linear", "greyskull", "double", "triple", "off"] {
      let S = Self.twice(Self.doc(prog: prog))
      let rows = Self.work(Self.entries(S)[0])
      #expect(rows.count == 3, "\(prog): the set count is the routine's")
      #expect(rows.allSatisfy { $0["w"] == .num(60) && $0["r"] == .num(5) }, "\(prog): \(rows)")
      // The policy stays in the document (a backup and the web still have it).
      #expect(JS.arrayOf(JS.arrayOf(S["routines"])[0]["ex"]).first?["prog"] == .string(prog))
    }
  }

  @Test func startFromLastTakesLastTimesSetsLiterally() {
    var S = Self.doc(startFrom: "last")
    // Last time: 62.5 × 6, 60 × 5, 57.5 × 4 (typed by hand), all done.
    var A = Self.begin(S, at: Self.t0)
    for (i, (w, r)) in [(62.5, 6.0), (60, 5), (57.5, 4)].enumerated() {
      A = Live.setField(A, 0, i, "w", .num(w)); A = Live.setField(A, 0, i, "r", .num(r))
    }
    S = Self.finish(S, Live.markAllSetsDone(A), at: Self.t0)
    let bench = Self.entries(S)[0]
    #expect(Self.work(bench).map { $0["w"] } == [.num(62.5), .num(60), .num(57.5)])
    #expect(Self.work(bench).map { $0["r"] } == [.num(6), .num(5), .num(4)])
    #expect(Today.routinePreview(.object(S), Self.R, unit: "kg")[0].line == "3 sets × 6 @ 62.5 kg")
    // The same history with "start from the plan": the routine's numbers.
    S["startFrom"] = .string("plan")
    #expect(Self.work(Self.entries(S)[0]).allSatisfy { $0["w"] == .num(60) && $0["r"] == .num(5) })
  }

  @Test func aSideLeftOpenKeepsThePlanForThatSide() {
    var S = Self.doc(startFrom: "last")
    var A = Self.begin(S, at: Self.t0)
    // The per-side exercise's first set: L 22.5 × 9 done, R typed 25 × 7 but never ticked.
    A = Live.setSideField(A, 1, 0, "L", "w", .num(22.5)); A = Live.setSideField(A, 1, 0, "L", "r", .num(9))
    A = Live.setSideField(A, 1, 0, "R", "w", .num(25)); A = Live.setSideField(A, 1, 0, "R", "r", .num(7))
    A = Live.toggle(A, 1, 0, side: "L", now: Self.t0 + 60_000).active
    S = Self.finish(S, A, at: Self.t0)
    let side = Self.entries(S)[1]
    let first = Self.work(side)[0]["sides"]
    #expect(first?["L"]?["w"] == .num(22.5) && first?["L"]?["r"] == .num(9), "the done side, as it was")
    #expect(first?["R"]?["w"] == .num(20) && first?["R"]?["r"] == .num(8), "the open side: the plan")
    // Previous names the side that was done, and only that one.
    let prev = History.previousSideLabels(.object(S), side, active: nil)
    #expect(prev[0].l == "22.5 kg × 9" && prev[0].r == nil)
    // The second set was not done at all: the plan.
    #expect(Self.work(side)[1]["sides"]?["L"]?["w"] == .num(20))
  }

  @Test func noHistoryStartsFromThePlan() {
    for startFrom in ["plan", "last"] {
      let rows = Self.work(Self.entries(Self.doc(startFrom: startFrom))[0])
      #expect(rows.count == 3 && rows.allSatisfy { $0["w"] == .num(60) && $0["r"] == .num(5) }, "\(startFrom)")
    }
  }

  @Test func warmUpsAreBuiltOnTheRowsThatStart() {
    var S = Self.doc(startFrom: "last")
    var r = JS.objectOf(JS.arrayOf(S["routines"])[0]); var ex = JS.arrayOf(r["ex"]); var b = JS.objectOf(ex[0])
    b["warmupSets"] = .num(2); ex[0] = .object(b); r["ex"] = .array(ex); S["routines"] = .array([.object(r)])
    S = Self.twice(S)
    let rows = JS.arrayOf(Self.entries(S)[0]["sets"])
    #expect(rows.filter(WorkoutModel.isWarmupRow).count == 2)
    #expect(Self.work(Self.entries(S)[0]).count == 3)
    #expect(rows.filter(WorkoutModel.isWarmupRow).allSatisfy { JS.number($0["w"]) < 60 })
  }
}
