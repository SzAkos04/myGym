import Foundation
import Testing
@testable import GymKit

/// The workout's Previous column (Strong's): beside each set, what the same set (k-th warm-up to k-th warm-up, k-th working
/// set to k-th working set) did in the most recent earlier workout with logged work for that exercise, in any routine.
/// Read-only and fixed for the session.
@Suite struct PreviousTests {
  static let bench: JSON = .string("0025")
  static func row(_ w: Double, _ r: Double, done: Bool = true, warm: Bool = false) -> JSON {
    var o: Obj = ["w": .num(w), "r": .num(r)]
    if done { o["done"] = .bool(true) }
    if warm { o["phase"] = .string("warmup"); o["warmup"] = .bool(true) }
    return .object(o)
  }
  static func side(_ l: Double, _ r: Double, lDone: Bool = true, rDone: Bool = true) -> JSON {
    .object(["w": .num(10), "r": .num(l + r), "sides": .object(["L": .object(["w": .num(10), "r": .num(l), "done": .bool(lDone)]),
                                                         "R": .object(["w": .num(10), "r": .num(r), "done": .bool(rDone)])])])
  }
  static func workout(_ id: String, _ start: Double, rid: String, _ sets: [JSON], target: Obj = ["mode": .string("reps")]) -> JSON {
    .object(["id": .string(id), "d": .string("2026-12-0\(Int(start))"), "start": .num(start * 86_400_000), "routineIds": .array([.string(rid)]),
             "entries": .array([.object(["id": bench, "rid": .string(rid), "target": .object(target), "sets": .array(sets)])])])
  }
  static func active(_ sets: [JSON], rid: String = "B", start: Double = 9, extra: Obj = [:]) -> (S: JSON, entry: JSON, active: JSON) {
    let entry: JSON = .object(["id": bench, "rid": .string(rid), "target": .object(["mode": .string("reps"), "sets": .num(Double(sets.count))]), "sets": .array(sets)])
    var a: Obj = ["id": .string("live"), "start": .num(start * 86_400_000), "routineIds": .array([.string(rid)]), "entries": .array([entry])]
    a.merge(extra) { $1 }
    return (.null, entry, .object(a))
  }
  static func labels(_ workouts: [JSON], _ today: [JSON], extra: Obj = [:], start: Double = 9, unit: String = "kg",
                     locale: Locale = Labels.posix) -> [String?] {
    let t = active(today, start: start, extra: extra)
    var S: Obj = ["unit": .string(unit), "workouts": .array(workouts)]
    S["active"] = t.active
    return History.previousLabels(.object(S), t.entry, active: t.active, locale: locale)
  }
  static let olderB = workout("wB", 3, rid: "B", [row(50, 10)])
  static let newerA = workout("wA", 5, rid: "A", [row(0, 6, warm: true), row(60, 8), row(62.5, 6), row(62.5, 5)])
  static func warmups(_ n: Int) -> [JSON] { (0..<n).map { _ in row(20, 5, done: false, warm: true) } }
  static func open(_ n: Int, w: Double = 60) -> [JSON] { (0..<n).map { _ in row(w, 10, done: false) } }

  @Test func theAcceptanceCaseTheNewestSessionInAnyRoutineSetBySet() {
    #expect(Self.labels([Self.olderB, Self.newerA], Self.warmups(1) + Self.open(5))
            == ["0 kg × 6 (W)", "60 kg × 8", "62.5 kg × 6", "62.5 kg × 5", nil, nil])
  }

  @Test func todaysTypedValuesDoNotMoveIt() {
    var today = Self.open(5)
    today[1] = Self.row(65, 5)
    today.append(Self.row(65, 5, done: false))          // a sixth set added today
    #expect(Self.labels([Self.olderB, Self.newerA], today) == ["60 kg × 8", "62.5 kg × 6", "62.5 kg × 5", nil, nil, nil])
  }

  @Test func warmUpsPairWithWarmUpsAndWorkSetsWithWorkSetsWhateverTheCounts() {
    // Two warm-ups today against one last time: the second has none; the first work set is still the first.
    #expect(Self.labels([Self.newerA], Self.warmups(2) + Self.open(3)) == ["0 kg × 6 (W)", nil, "60 kg × 8", "62.5 kg × 6", "62.5 kg × 5"])
    // None today against one last time.
    #expect(Self.labels([Self.newerA], Self.open(1)) == ["60 kg × 8"])
    // Warm-ups placed after a work set still count as warm-ups.
    #expect(Self.labels([Self.newerA], Self.open(1) + Self.warmups(1)) == ["60 kg × 8", "0 kg × 6 (W)"])
  }

  @Test func zeroIsALoadAndADecimalCommaLocaleWritesOne() {
    let w = Self.workout("z", 5, rid: "A", [Self.row(0, 12), Self.row(17.5, 4)])
    #expect(Self.labels([w], Self.open(3)) == ["0 kg × 12", "17.5 kg × 4", nil])
    #expect(Self.labels([w], Self.open(2), locale: Locale(identifier: "hu_HU")) == ["0 kg × 12", "17,5 kg × 4"])
    #expect(Self.labels([w], Self.open(2), unit: "lb") == ["0 lb × 12", "17.5 lb × 4"])
  }

  @Test func aFirstEverExerciseHasNothing() {
    #expect(Self.labels([], Self.warmups(1) + Self.open(3)) == [nil, nil, nil, nil])
    let other: JSON = .object(["id": .string("w"), "start": .num(1), "entries": .array([.object(["id": .string("0047"), "sets": .array([Self.row(80, 5)])])])])
    #expect(Self.labels([other], Self.open(2)) == [nil, nil])
  }

  @Test func chronologyNotArrayOrderPicksTheSession() {
    // An import can leave the newer workout before the older one in the array.
    #expect(Self.labels([Self.newerA, Self.olderB], Self.open(2)) == ["60 kg × 8", "62.5 kg × 6"])
  }

  @Test func anOlderSessionSeesOnlyWhatCameBeforeIt() {
    // Editing the A workout itself: it and everything after it are out; the older B session is the reference.
    #expect(Self.labels([Self.olderB, Self.newerA], Self.open(2), extra: ["editingWorkoutId": .string("wA")], start: 5) == ["50 kg × 10", nil])
    // Logged into the past, before A: the same.
    #expect(Self.labels([Self.olderB, Self.newerA], Self.open(2), start: 4) == ["50 kg × 10", nil])
  }

  @Test func aPartialSessionKeepsItsGapsAndAnEmptyOneIsSkipped() {
    let partial = Self.workout("p", 6, rid: "A", [Self.row(60, 8), Self.row(62.5, 6, done: false), Self.row(62.5, 4)])
    #expect(Self.labels([Self.newerA, partial], Self.open(3)) == ["60 kg × 8", nil, "62.5 kg × 4"])
    let nothing = Self.workout("n", 7, rid: "A", [Self.row(70, 5, done: false), Self.row(20, 5, warm: true)])
    #expect(Self.labels([Self.newerA, nothing], Self.open(1)) == ["60 kg × 8"], "only a warm-up done is not comparable work")
  }

  @Test func leftAndRightStayApart() {
    let target: Obj = ["mode": .string("reps"), "side": .bool(true)]
    let w = Self.workout("s", 5, rid: "A", [Self.side(8, 7), Self.side(8, 6, rDone: false)], target: target)
    #expect(Self.labels([w], Self.open(2)) == ["L 10 kg × 8 · R 10 kg × 7", "L 10 kg × 8 · R —"])
  }

  @Test func anotherWayOfLoggingItIsNotComparable() {
    let timed = Self.workout("t", 6, rid: "A", [.object(["sec": .num(45), "done": .bool(true)])], target: ["mode": .string("time")])
    #expect(Self.labels([Self.newerA, timed], Self.open(1)) == ["60 kg × 8"])
  }

  @Test func theLoadKeepsItsMeaningAddedWeightOnABodyweightLift() {
    let w = Self.workout("bw", 5, rid: "A", [Self.row(10, 12)], target: ["mode": .string("reps"), "bodyweight": .bool(true)])
    #expect(Self.labels([w], Self.open(1)) == ["+10 kg × 12"])
    let none = Self.workout("bw0", 5, rid: "A", [Self.row(0, 12)], target: ["mode": .string("reps"), "bodyweight": .bool(true)])
    #expect(Self.labels([none], Self.open(1)) == ["BW × 12"])
  }

  @Test func lastEntryForStillPrefersTheRoutineItsCallersAskFor() {
    let S: JSON = .object(["workouts": .array([Self.newerA, Self.olderB])])
    #expect(History.lastEntryFor(S, Self.bench, .string("B"))?["d"] == Self.olderB["d"])
  }
}
