import Foundation
import Testing
@testable import GymKit

/// The quick path: a routine's working sets set beside each exercise, a session started straight from it with that many
/// rows, and weigh-ins gone from the app while the ones a profile already holds stay in its document.
@MainActor @Suite struct StrongFlowTests {
  static func routine(_ id: String, sets: Double) -> JSON {
    .object(["id": .string(id), "name": .string("Routine \(id)"), "ex": .array([.object(["id": .string("0025"), "sets": .num(sets), "reps": .num(8), "mode": .string("reps")])])])
  }
  static func workRows(_ a: Obj?) -> Int {
    JS.arrayOf(JS.arrayOf(a?["entries"]).first?["sets"]).filter { !WorkoutModel.isWarmupRow($0) }.count
  }

  @Test func aDraftSetsTheCountOfOneExerciseInOneRoutineOnly() {
    var d = RoutineDraft(base: Self.routine("A", sets: 3).object, id: "A")
    d.setSets(0, 5)
    #expect(JS.arrayOf(d.draft["ex"]).first?["sets"] == .num(5))
    #expect(JS.arrayOf(d.base?["ex"]).first?["sets"] == .num(3), "the saved routine is untouched until Save")
    d.setSets(0, 0); #expect(JS.arrayOf(d.draft["ex"]).first?["sets"] == .num(1), "at least one")
    d.setSets(0, 99); #expect(JS.arrayOf(d.draft["ex"]).first?["sets"] == .num(Double(RoutineDraft.maxSets)))
    d.setSets(7, 4); #expect(JS.arrayOf(d.draft["ex"]).count == 1, "an index past the end changes nothing")
    #expect(RoutineDraft.workingSets(JS.arrayOf(d.draft["ex"])[0]) == RoutineDraft.maxSets)
    #expect(RoutineDraft.workingSets(.object(["id": .string("0025")])) == 1, "no count reads as one")
  }

  @Test func savedCountsStartThatManyRowsAndASessionEditLeavesTheRoutine() {
    let s = World().open()
    s.commit(["unit": .string("kg"), "workouts": .array([]), "routines": .array([Self.routine("A", sets: 3), Self.routine("B", sets: 3)])])
    var d = RoutineDraft(base: s.routines[1].object, id: "B")
    d.setSets(0, 5)
    s.apply([d.saveOp])
    // A cancelled edit: a draft that is dropped changes nothing.
    var cancelled = RoutineDraft(base: s.routines[0].object, id: "A")
    cancelled.setSets(0, 8)
    #expect(s.routines.map { JS.arrayOf($0["ex"]).first?["sets"] } == [.num(3), .num(5)])

    s.start([.string("B")])
    #expect(Self.workRows(s.active) == 5)
    #expect(s.active?["bw"] == .null, "no weigh-in on the way in")
    s.addSet(0)
    _ = s.removeSet(0, 0); _ = s.removeSet(0, 0)
    #expect(Self.workRows(s.active) == 4)
    #expect(s.routines.map { JS.arrayOf($0["ex"]).first?["sets"] } == [.num(3), .num(5)], "the session's sets stay the session's")
    s.discard()
    s.start([.string("A")])
    #expect(Self.workRows(s.active) == 3)
  }

  @Test func aLegacyProfileWithWeighInsRoundTripsThroughImportAndExport() throws {
    let legacy: Obj = ["unit": .string("kg"), "weighIn": .bool(true), "showWeightCard": .bool(true), "targetW": .num(78),
                       "bodyweight": .array([.object(["d": .string("2026-11-30"), "w": .num(81.2), "t": .num(1)]),
                                             .object(["d": .string("2026-12-07"), "w": .num(80.6), "t": .num(2)])]),
                       "someFieldTheAppDoesNotKnow": .object(["kept": .bool(true)]),
                       "workouts": .array([]), "routines": .array([Self.routine("A", sets: 3)])]
    let s = World().open()
    try s.importBackup(JSON.object(legacy).data())
    s.start([.string("A")])
    #expect(s.active?["bw"] == .null)
    s.finish(.tickAll)
    let url = try #require(s.backupFile())
    let out = try GymDocument(data: Data(contentsOf: url)).raw
    for k in ["weighIn", "showWeightCard", "targetW", "bodyweight", "someFieldTheAppDoesNotKnow"] {
      #expect(out[k] == legacy[k], "\(k) comes back as it went in")
    }
    #expect(JS.arrayOf(out["workouts"]).count == 1)
  }

  // MARK: the screens' readers

  static func done(_ w: Double, _ r: Double, warm: Bool = false) -> JSON {
    var o: Obj = ["w": .num(w), "r": .num(r), "done": .bool(true)]
    if warm { o["phase"] = .string("warmup") }
    return .object(o)
  }
  static func saved(_ id: String, _ d: String, _ start: Double, rid: String, _ entries: [(String, [JSON])], prs: Int = 0) -> JSON {
    .object(["id": .string(id), "d": .string(d), "start": .num(start), "end": .num(start + 2_820_000), "name": .string("Routine \(rid)"),
             "routineIds": .array([.string(rid)]), "prs": .array((0..<prs).map { _ in .string("0025") }),
             "entries": .array(entries.map { .object(["id": .string($0.0), "rid": .string(rid), "target": .object(["mode": .string("reps")]), "sets": .array($0.1)]) })])
  }

  @Test func anExerciseAddedToAnEmptyWorkoutComesWithItsSets() {
    let a = Live.begin(.object(["unit": .string("kg"), "workouts": .array([]), "routines": .array([])]), routineIds: [], bw: nil, now: 1, id: "x", today: "2026-12-09")
    #expect(JS.arrayOf(a["entries"]).isEmpty)
    let next = Live.addExercise(.object(["unit": .string("kg")]), a, .string("0025"))
    let e = JS.arrayOf(next["entries"])
    #expect(e.count == 1 && e[0]["id"] == .string("0025"))
    #expect(Self.workRows(next) == 3, "the default three sets")
  }

  @Test func aWorkoutCardListsEachExerciseWithItsDoneSetsAndBestSet() {
    let w = Self.saved("w", "2026-10-13", 1, rid: "A", [("0025", [Self.done(20, 10, warm: true), Self.done(60, 8), Self.done(62.5, 6), Self.done(62.5, 7)]),
                                                         ("0047", [Self.done(0, 12), .object(["w": .num(40), "r": .num(5)])])])
    let lines = Stats.cardLines(w, S: .object(["unit": .string("kg")]), locale: Labels.posix)
    #expect(lines.map(\.sets) == [3, 1], "working sets done, warm-ups and undone sets out")
    #expect(lines.map(\.best) == ["62.5 kg × 7", "0 kg × 12"], "the heaviest, then the most reps at it")
  }

  @Test func theCalendarKnowsTrainingDaysTwiceADayAndEachRoutinesLastDay() {
    let ws = [Self.saved("a", "2026-10-09", 3, rid: "A", []), Self.saved("b", "2026-10-13", 5, rid: "B", []),
              Self.saved("c", "2026-10-13", 6, rid: "A", []), Self.saved("old", "2026-09-04", 1, rid: "A", [])]
    let S: JSON = .object(["workouts": .array(ws)])
    #expect(Stats.workoutsOn(S, "2026-10-13").map { JS.string($0["id"]) } == ["c", "b"], "both, newest first")
    #expect(Stats.months(S, through: "2026-12-09") == ["2026-09", "2026-10", "2026-11", "2026-12"])
    #expect(Stats.months(.object([:]), through: "2026-12-09") == ["2026-12"])
    #expect(Stats.lastPerformed(S, .string("A")) == "2026-10-13", "by time, not array order")
    #expect(Stats.lastPerformed(S, .string("Z")) == nil)
  }
}
