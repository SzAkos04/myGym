import Foundation
import Testing
@testable import GymKit

/// 14. Calendar days in the phone's own zone, around the clock changes of both sides of the Atlantic: a day stays one
/// day, a week seven, whatever zone the phone (or the Mac running the tests) is in.
@Suite struct TimeZoneTests {
  static let zones = ["Europe/Budapest", "America/Los_Angeles", "Australia/Lord_Howe", "Asia/Kolkata"].map { TimeZone(identifier: $0)! }
  /// EU spring and autumn changes (2026-03-29, 2026-10-25), US ones (2026-03-08, 2026-11-01).
  static let changes = ["2026-03-29", "2026-10-25", "2026-03-08", "2026-11-01"]

  @Test(arguments: zones) func aDayIsOneDayAcrossAClockChange(zone: TimeZone) {
    Dates.$zone.withValue(zone) {
      for d in Self.changes {
        #expect(Dates.noon(d).map(Dates.isoOf) == d, "\(zone.identifier) \(d)")
        let week = Today.weekDays(.object([:]), d)
        #expect(week.count == 7)
        #expect(Set(week.map(\.iso)).count == 7 && week.map(\.iso) == week.map(\.iso).sorted(), "\(zone.identifier) \(week.map(\.iso))")
        #expect(week.first?.letter == "M" && week.contains { $0.iso == d && $0.today })
      }
      // the week of the US autumn change, Monday first and Sunday first
      #expect(Dates.weekStart("2026-11-01", 1) == "2026-10-26" && Dates.weekStart("2026-11-01", 0) == "2026-11-01")
      #expect(Today.weekDays(.object(["weekStart": .num(0)]), "2026-11-03").map(\.iso) ==
              ["2026-11-01", "2026-11-02", "2026-11-03", "2026-11-04", "2026-11-05", "2026-11-06", "2026-11-07"])
      // a workout logged the evening before the EU spring change, and one the evening of it, are two days of one week
      let S: JSON = .object(["workouts": .array([.object(["d": .string("2026-03-28")]), .object(["d": .string("2026-03-29")])])])
      #expect(Today.weekDays(S, "2026-03-29").filter(\.trained).map(\.iso) == ["2026-03-28", "2026-03-29"])
      #expect(Today.streakWeeks(S, "2026-03-29") == 1)
    }
  }

  @Test func theProductReadsThePhonesOwnZone() {
    // Nothing pinned: the phone's zone (the app never sets Dates.zone).
    #expect(Dates.zone == nil)
    #expect(Dates.calendar.timeZone == TimeZone.current)
  }
}
