import Foundation
import Testing
@testable import GymKit

/// The small numbers the Gym dark screens show: this week against the plan, the streak, the save bar, the summary.
@Suite struct HomeStatsTests {
  static func w(_ d: String, start: Double = 0, end: Double = 0) -> JSON {
    .object(["d": .string(d), "start": .num(start), "end": .num(end)])
  }
  // Mon–Thu planned (four training days); Tuesday 2026-11-24 is "today".
  let S: JSON = .object([
    "routines": .array([.object(["id": .string("a")])]),
    "week": .object(["1": .string("a"), "2": .string("a"), "3": .array([.string("a")]), "4": .string("a"), "5": .array([])]),
    "workouts": .array([
      w("2026-11-23"), w("2026-11-24"),                    // this week (from Monday 23rd): 2
      w("2026-11-17"),                                     // last week
      w("2026-11-10"), w("2026-11-12"),                    // the week before
      // 2026-11-02 week: none, which ends the streak
      w("2026-10-27"),
    ]),
  ])

  @Test func thisWeekCountsWorkoutsAgainstThePlannedDays() {
    let wk = Today.week(S, "2026-11-24")
    #expect(wk.done == 2 && wk.planned == 4)
  }

  @Test func theWeekStartsOnTheProfilesFirstDay() {
    var s = S.object!
    s["weekStart"] = .num(0)                               // Sunday: 22–28 Nov, the same two
    #expect(Today.week(.object(s), "2026-11-24").done == 2)
    // Asked on Sunday the 22nd: the web's weekTally counts the week's workouts whatever their day (on the phone the
    // day asked is always today, so a later one cannot exist yet).
    #expect(Today.week(.object(s), "2026-11-22").done == 2)
  }

  @Test func theStreakCountsWeeksInARowWithAWorkout() {
    #expect(Today.streakWeeks(S, "2026-11-24") == 3)       // this week, last week, the week before
    // A new week without a workout yet does not break it: it counts up to last week.
    #expect(Today.streakWeeks(S, "2026-11-30") == 3)
    #expect(Today.streakWeeks(S, "2026-12-07") == 0)       // a whole week missed
    #expect(Today.streakWeeks(.object([:]), "2026-11-24") == 0)
  }

  @Test func theSaveBarSaysHowManySetsAreDone() {
    let active: JSON = .object(["entries": .array([
      .object(["sets": .array([.object(["done": .bool(true)]), .object([:]), .object([:])])]),
      .object(["sets": .array([.object(["done": .bool(true)])])]),
    ])])
    #expect(Today.setsLabel(active) == "2/4 sets")
    #expect(Today.setsLabel(.object([:])) == "0/0 sets")
  }

  @Test func aFinishedWorkoutReadsAsMinutesAndSets() {
    var w = Self.w("2026-11-24", start: 0, end: 52 * 60000 + 20000).object!
    w["entries"] = .array([.object(["sets": .array([.object(["done": .bool(true)]), .object(["done": .bool(true), "warmup": .bool(true)])])])])
    #expect(Today.sessionLine(.object(w)) == "52 min · 1 set")
    #expect(Today.sessionLine(Self.w("2026-11-24")) == "0 sets")   // no times: no minutes
    #expect(Today.sessionLine(Self.w("2026-11-24", start: 0, end: 20000)) == "0 sets")  // under half a minute: no "0 min"
  }

  @Test func theWeekStripShowsEachDayFromTheFirstDayOfTheWeek() {
    let days = Today.weekDays(S, "2026-11-24")
    #expect(days.map(\.letter) == ["M", "T", "W", "T", "F", "S", "S"])
    #expect(days.map(\.iso).first == "2026-11-23" && days.map(\.iso).last == "2026-11-29")
    #expect(days.map(\.trained) == [true, true, false, false, false, false, false])
    #expect(days.map(\.planned) == [true, true, true, true, false, false, false])   // Friday's list is empty
    #expect(days.map(\.today) == [false, true, false, false, false, false, false])
    var s = S.object!; s["weekStart"] = .num(0)
    #expect(Today.weekDays(.object(s), "2026-11-24").map(\.letter).first == "S")
  }

  @Test func anExerciseIsDoneWhenEverySetAndBothSidesAre() {
    let half: JSON = .object(["sides": .object(["L": .object(["done": .bool(true)]), "R": .object([:])])])
    let both: JSON = .object(["sides": .object(["L": .object(["done": .bool(true)]), "R": .object(["done": .bool(true)])])])
    #expect(Today.entryDone(.object(["sets": .array([.object(["done": .bool(true)]), both])])))
    #expect(!Today.entryDone(.object(["sets": .array([.object(["done": .bool(true)]), half])])))
    #expect(!Today.entryDone(.object(["sets": .array([])])))
  }
}
