import Foundation
import Testing
@testable import GymKit

/// Saving a session with sets still open: tick them all, or leave them out of the saved workout.
@Suite struct LiveFinishTests {
  static let side: JSON = .object(["sides": .object(["L": .object(["w": .num(10), "r": .num(8), "done": .bool(true)]), "R": .object(["w": .num(10), "r": .num(8)])])])
  let A: Obj = ["id": .string("a"), "d": .string("2026-11-24"), "start": .num(1_770_000_000_000), "name": .string("Pull"),
    "entries": .array([
      .object(["id": .string("0025"), "sets": .array([.object(["w": .num(60), "r": .num(8), "done": .bool(true)]), .object(["w": .num(60), "r": .num(8)]), side])]),
      .object(["id": .string("0047"), "sets": .array([.object(["w": .num(40), "r": .num(10)])])]),   // nothing done
    ])]

  @Test func droppingTheOpenSetsKeepsWhatWasDoneEvenHalfAPerSideSet() {
    let out = Live.dropUnfinished(A)
    let entries = JS.arrayOf(out["entries"])
    #expect(JS.arrayOf(entries[0]["sets"]).count == 2)       // the done set and the half-done per-side one
    #expect(JS.arrayOf(entries[1]["sets"]).isEmpty)          // finish drops the empty exercise
    #expect(History.setsDone(.object(out)) == History.setUnitsTotal(out["entries"]) - 1)  // only the open side is left (a side is one unit)
  }

  @Test func savedWithoutTheOpenSetsTheWorkoutHasOnlyLoggedWork() throws {
    let S: Obj = ["unit": .string("kg"), "workouts": .array([]), "active": .object(Live.dropUnfinished(A))]
    let f = try #require(Live.finish(S, now: 1_770_003_600_000, mode: .dropUnfinished))
    let entries = JS.arrayOf(f.workout["entries"])
    #expect(entries.count == 1)
    #expect(JS.arrayOf(entries[0]["sets"]).count == 2)
  }

  @Test func tickingAllLeavesNothingOpen() {
    let out = Live.markAllSetsDone(A)
    #expect(History.setsDone(.object(out)) == History.setUnitsTotal(out["entries"]))
    #expect(out["id"] == A["id"] && out["name"] == A["name"])   // only the entries change
  }
}
