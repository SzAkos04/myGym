import Foundation
import Testing
@testable import GymKit

/// The workout screen's one panel: which set is "current", and the row edits it offers (warm-up/work, copy, note).
@Suite struct CurrentSetTests {
  static func row(_ w: Double, _ r: Double, done: Bool = false, warm: Bool = false) -> JSON {
    var o: Obj = ["w": .num(w), "r": .num(r)]
    if done { o["done"] = .bool(true) }
    if warm { o["phase"] = .string("warmup"); o["warmup"] = .bool(true) }
    return .object(o)
  }
  static func side(lDone: Bool, rDone: Bool) -> JSON {
    .object(["sides": .object(["L": .object(["w": .num(10), "r": .num(8), "done": .bool(lDone)]),
                               "R": .object(["w": .num(10), "r": .num(8), "done": .bool(rDone)])])])
  }
  static func A(_ entries: [[JSON]], sg: [String?] = []) -> Obj {
    ["entries": .array(entries.enumerated().map { k, sets in
      var e: Obj = ["id": .string("ex\(k)"), "sets": .array(sets)]
      if k < sg.count, let g = sg[k] { e["sg"] = .string(g) }
      return .object(e)
    })]
  }

  @Test func theFirstOpenSetInOrderWarmUpsFirst() {
    let a = Self.A([[Self.row(40, 10, done: true, warm: true), Self.row(60, 8, done: true), Self.row(60, 8)], [Self.row(20, 12)]])
    #expect(Live.nextOpen(a) == Live.Cursor(idx: 0, i: 2))
  }

  @Test func aPerSideSetIsOpenUntilBothSidesAreDone() {
    #expect(Live.nextOpen(Self.A([[Self.side(lDone: false, rDone: false)]])) == Live.Cursor(idx: 0, i: 0, side: "L"))
    #expect(Live.nextOpen(Self.A([[Self.side(lDone: true, rDone: false)]])) == Live.Cursor(idx: 0, i: 0, side: "R"))
    #expect(Live.nextOpen(Self.A([[Self.side(lDone: true, rDone: true)], [Self.row(5, 5)]])) == Live.Cursor(idx: 1, i: 0))
  }

  @Test func aSupersetAlternatesRoundByRound() {
    let a = Self.A([[Self.row(50, 8, done: true), Self.row(50, 8)], [Self.row(20, 12), Self.row(20, 12)]], sg: ["s", "s"])
    #expect(Live.nextOpen(a) == Live.Cursor(idx: 1, i: 0))
  }

  @Test func nothingOpenIsNil() {
    #expect(Live.nextOpen(Self.A([[Self.row(1, 1, done: true)]])) == nil)
    #expect(Live.nextOpen([:]) == nil)
  }

  @Test func aWorkSetBecomesAWarmUpAndBack() {
    let a = Self.A([[Self.row(60, 8), Self.row(60, 8)]])
    let warm = Live.makeWarmup(a, 0, 1)
    #expect(WorkoutModel.isWarmupRow(JS.arrayOf(warm["entries"])[0]["sets"]?.array?[0]))
    let back = Live.makeWork(warm, 0, 0)
    #expect(!JS.arrayOf(JS.arrayOf(back["entries"])[0]["sets"]).contains { WorkoutModel.isWarmupRow($0) })
  }

  @Test func aCopiedSetIsUntickedAndBelowIt() {
    let a = Self.A([[Self.row(60, 8, done: true)]])
    let sets = JS.arrayOf(JS.arrayOf(Live.copySet(a, 0, 0)["entries"])[0]["sets"])
    #expect(sets.count == 2)
    #expect(JS.number(sets[1]["w"]) == 60 && !JS.truthy(sets[1]["done"]))
  }

  @Test func anExerciseNoteIsSetAndClearedAndReachesTheSavedWorkout() throws {
    let a = Live.setNote(Self.A([[Self.row(60, 8, done: true)]]), 0, "  seat 4  ")
    #expect(JS.arrayOf(a["entries"])[0]["note"] == .string("  seat 4  "))
    #expect(JS.arrayOf(Live.setNote(a, 0, "  ")["entries"])[0]["note"] == nil)
    var S: Obj = ["unit": .string("kg"), "workouts": .array([])]
    var act = a; act["id"] = .string("w"); act["d"] = .string("2026-12-09"); act["start"] = .num(1_796_000_000_000)
    S["active"] = .object(act)
    let f = try #require(Live.finish(S, now: 1_796_000_600_000))
    #expect(JS.arrayOf(f.workout["entries"])[0]["note"] == .string("seat 4"))
  }
}
