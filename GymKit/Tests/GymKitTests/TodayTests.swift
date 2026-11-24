import Foundation
import Testing
@testable import GymKit

@Suite struct TodayTests {
  let S: JSON = .object([
    "routines": .array([.object(["id": .string("a"), "name": .string("A")]), .object(["id": .string("b"), "name": .string("B")])]),
    "week": .object(["2": .string("a"), "3": .array([.string("a"), .string("gone"), .string("b")])]),   // Tue: a; Wed: a + b
    "dayPlan": .object(["2026-11-25": .string("b"), "2026-11-26": .string("rest"), "2026-11-27": .string("gone")]),
  ])

  @Test func theWeekdayHoldsItsRoutinesAndAnOverrideWins() {
    #expect(Today.routineIds(S, "2026-11-24") == [.string("a")])                      // Tuesday
    #expect(Today.routineIds(S, "2026-11-25") == [.string("b")])                      // Wednesday, overridden
    #expect(Today.routineIds(S, "2026-12-02") == [.string("a"), .string("b")])        // Wednesday: a deleted routine drops out
    #expect(Today.routineIds(S, "2026-11-26") == [])                                  // rest
    #expect(Today.routineIds(S, "2026-11-27") == [])                                  // an override naming nothing: the weekday (Friday, empty)
    #expect(Today.routineIds(S, "x") == [])
  }

  @Test func numbersReadAsTheWebPrintsThem() {
    #expect(Today.num(62.5) == "62.5")
    #expect(Today.num(60) == "60")
    #expect(Today.num(101.25) == "101.3")
    #expect(Today.num(101.25, decimals: 2) == "101.25")
    #expect(Today.num(-2.5) == "-2.5")
  }

  @Test func exerciseNamesComeFromTheCatalogue() {
    #expect(Today.exerciseName(.string("0025")) == "Barbell bench press")
    #expect(Today.exerciseName(.string("nope")) == "Unknown exercise")
  }
}
