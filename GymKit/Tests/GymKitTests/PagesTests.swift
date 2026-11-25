import Foundation
import Testing
@testable import GymKit

@Suite(.serialized) struct LibraryTests {
  @Test func theListLeavesOutTheForksHiddenKindsUnlessUsed() throws {
    let all = Library.listed(.object([:]))
    #expect(!all.isEmpty && all.allSatisfy { !Library.hiddenCategories.contains(JS.string($0["cat"])) })
    let stretch = try #require(Catalog.shared.exercises.first { $0["cat"] == .string("stretching") })
    let used: JSON = .object(["workouts": .array([.object(["entries": .array([.object(["id": stretch["id"]!])])])])])
    #expect(Library.listed(used).contains { $0["id"] == stretch["id"] }, "an exercise once logged stays findable")
  }

  @Test func ownExercisesComeFirst() {
    Catalog.shared.registerCustom(.array([.object(["id": .string("c1"), "n": .string("Garage press"), "bp": .string("chest"), "eq": .string("barbell")])]))
    defer { Catalog.shared.registerCustom(nil) }
    let S: JSON = .object(["customEx": .array([.object(["id": .string("c1"), "n": .string("Garage press"), "bp": .string("chest"), "eq": .string("barbell")])])])
    #expect(Library.listed(S).first?["id"] == .string("c1"))
  }

  @Test func searchFindsByEveryWordAndPutsNameStartsFirst() {
    let list = Library.listed(.object([:]))
    let hits = Library.search(list, "bench press")
    #expect(!hits.isEmpty && hits.allSatisfy { JS.string($0["n"]).lowercased().contains("bench") })
    #expect(JS.string(hits.first?["n"]).lowercased().hasPrefix("bench") || JS.string(hits.first?["n"]).lowercased().contains("bench press"))
    #expect(Library.search(list, "barbell bench").contains { $0["id"] == .string("0025") })
    #expect(Library.search(list, "  ").count == list.count)
    #expect(Library.search(list, "Bícéps").contains { JS.string($0["n"]).contains("biceps") }, "accents and case do not matter")
    #expect(Library.search(list, "zzzqqq").isEmpty)
    #expect(Library.search(list, "chest", bodyPart: "back").isEmpty || Library.search(list, "chest", bodyPart: "back").allSatisfy { $0["bp"] == .string("back") })
  }
}

@Suite struct ExerciseHistoryTests {
  static let S: JSON = .object(["unit": .string("kg"), "workouts": .array([
    .object(["id": .string("a"), "d": .string("2026-11-01"), "start": .num(1), "entries": .array([
      .object(["id": .string("0025"), "sets": .array([.object(["w": .num(60), "r": .num(8), "done": .bool(true)]), .object(["w": .num(65), "r": .num(5), "done": .bool(true)])])])])]),
    .object(["id": .string("b"), "d": .string("2026-11-08"), "start": .num(2), "entries": .array([
      .object(["id": .string("0025"), "sets": .array([.object(["w": .num(40), "r": .num(10), "done": .bool(true), "phase": .string("warmup")]),
                                                     .object(["w": .num(70), "r": .num(3), "done": .bool(true)]), .object(["w": .num(70), "r": .num(2)])])])])]),
  ])])

  @Test func eachSessionNewestFirstWithItsWorkSetsAndBest() {
    let h = Library.history(Self.S, .string("0025"))
    #expect(h.map(\.d) == ["2026-11-08", "2026-11-01"])
    #expect(h[0].sets == ["70×3"], "done work sets only: no warm-up, no unticked set")
    #expect(h[1].sets == ["60×8", "65×5"])
    #expect(h[0].top == 70 && h[1].top == 65)
    #expect(h[1].est == Session.estimate1RM(.num(60), .num(8)))
  }
}

@Suite struct StatsTests {
  @Test func weeksAreCountedBackFromThisOneMondayFirst() {
    let S: JSON = .object(["workouts": .array([
      .object(["d": .string("2026-11-24"), "start": .num(0), "end": .num(3_600_000), "entries": .array([.object(["id": .string("0025"), "sets": .array([.object(["w": .num(100), "r": .num(5), "done": .bool(true)])])])])]),
      .object(["d": .string("2026-11-23"), "entries": .array([.object(["id": .string("0025"), "sets": .array([.object(["w": .num(50), "r": .num(10), "done": .bool(true)])])])])]),
      .object(["d": .string("2026-11-22"), "entries": .array([])]),   // Sunday: the week before
    ])])
    let w = Stats.weeks(S, "2026-11-25", count: 3)
    #expect(w.map(\.start) == ["2026-11-09", "2026-11-16", "2026-11-23"])
    #expect(w.last?.workouts == 2 && w.last?.volume == 1000)
    #expect(w[1].workouts == 1 && w[1].volume == 0)
    let sundayFirst = Stats.weeks(.object(["weekStart": .num(0), "workouts": S["workouts"]!]), "2026-11-25", count: 1)
    #expect(sundayFirst.first?.start == "2026-11-22" && sundayFirst.first?.workouts == 3)
  }

  @Test func theMostTrainedExercisesFirst() {
    let S = ExerciseHistoryTests.S
    #expect(Stats.topExercises(S, limit: 3).map { JS.string($0) } == ["0025"])
  }
}

@Suite struct PlanTests {
  static let S: JSON = .object([
    "routines": .array([.object(["id": .string("r1"), "name": .string("A")]), .object(["id": .string("r2"), "name": .string("B")])]),
    "week": .object(["1": .array([.string("r1"), .string("r2")]), "3": .string("r2"), "5": .array([.string("gone")])]),
    "dayPlan": .object(["2026-11-26": .string("r2"), "2026-11-27": .string("r1")]),
  ])

  @Test func theWeekInOrderWithItsRoutines() {
    #expect(Plan.order(Self.S) == [1, 2, 3, 4, 5, 6, 0])
    #expect(Plan.order(.object(["weekStart": .num(0)])) == [0, 1, 2, 3, 4, 5, 6])
    #expect(Plan.routineIds(Self.S, 1) == [.string("r1"), .string("r2")])
    #expect(Plan.routineIds(Self.S, 3) == [.string("r2")], "a single id as the older web wrote it")
    #expect(Plan.routineIds(Self.S, 5) == [], "a routine deleted since drops out")
  }

  @Test func aDayIsWrittenAsTheWebWritesIt() {
    #expect(Plan.setDayOps(2, [.string("r1")]) == [Sync.setKeyOp("week", "2", .array([.string("r1")]))])
    #expect(Plan.setDayOps(2, []) == [Sync.setKeyOp("week", "2", nil)])
  }

  @Test func deletingARoutineTakesItOutOfTheWeekAndTheDateOverrides() {
    let ops = Plan.deleteRoutineOps(Self.S, "r2")
    let after = Sync.replay(ops, onto: JS.objectOf(Self.S))
    #expect(JS.arrayOf(after["routines"]).map { JS.string($0["id"]) } == ["r1"])
    #expect(after["week"] == JSON.object(["1": .array([.string("r1")]), "5": .array([.string("gone")])]))
    #expect(after["dayPlan"] == JSON.object(["2026-11-27": .string("r1")]))
  }
}
