import Foundation
import Testing
@testable import GymKit

/// Home's briefing (what goes up today, last time, recent records) and its progress tiles (lift trends,
/// bodyweight, the month): small numbers worked out from the profile, so the screen has something new each day.
@Suite struct BriefTests {
  static func set(_ w: Double, _ r: Double) -> JSON { .object(["w": .num(w), "r": .num(r), "done": .bool(true)]) }
  static func workout(_ d: String, _ t: Double, name: String = "Push", prs: [String] = [], entries: [JSON], mins: Double = 50) -> JSON {
    .object(["id": .string("w\(d)"), "d": .string(d), "start": .num(t), "end": .num(t + mins * 60000), "name": .string(name),
             "prs": .array(prs.map(JSON.string)), "vol": .num(5000), "entries": .array(entries)])
  }
  static func entry(_ id: String, _ sets: [JSON], top: Double? = nil) -> JSON {
    .object(["id": .string(id), "sets": .array(sets), "topW": top.map(JSON.num) ?? .null])
  }
  static let day = 86_400_000.0
  static let t0 = 1_793_000_000_000.0   // early November 2026

  // Bench (0025) three times, rising; squat (0043) twice; curl (0031) once.
  let S: JSON = .object([
    "unit": .string("kg"),
    "workouts": .array([
      workout("2026-11-02", t0, entries: [entry("0025", [set(70, 8)], top: 70), entry("0043", [set(100, 5)], top: 100)]),
      workout("2026-11-09", t0 + 7 * day, prs: ["0025"], entries: [entry("0025", [set(75, 8)], top: 75), entry("0031", [set(30, 10)], top: 30)]),
      workout("2026-11-20", t0 + 18 * day, name: "Legs", prs: ["0025", "0043"], entries: [entry("0025", [set(80, 6)], top: 80), entry("0043", [set(110, 5)], top: 110)], mins: 52),
    ]),
    "bodyweight": .array([
      .object(["d": .string("2026-10-20"), "w": .num(80.0)]),
      .object(["d": .string("2026-11-01"), "w": .num(79.4)]),
      .object(["d": .string("2026-11-22"), "w": .num(78.8)]),
    ]),
  ])

  @Test func theGreetingFollowsTheHour() {
    #expect(Today.greeting(hour: 6) == "Good morning")
    #expect(Today.greeting(hour: 13) == "Good afternoon")
    #expect(Today.greeting(hour: 21) == "Good evening")
    #expect(Today.greeting(hour: 2) == "Good evening")
  }

  @Test func lastTimeIsTheNewestWorkout() throws {
    let last = try #require(Today.lastSession(S, "2026-11-24"))
    #expect(last.name == "Legs" && last.daysAgo == 4 && last.mins == 52 && last.records == 2)
    #expect(Today.lastSession(.object([:]), "2026-11-24") == nil)
  }

  @Test func recentRecordsAreNewestFirstOncePerExercise() {
    let r = Today.recentRecords(S, limit: 3)
    #expect(r.map(\.id) == ["0025", "0043"])           // bench's older record is not repeated
    #expect(r.map(\.weight) == [80, 110])
  }

  @Test func liftTrendsAreTheMostTrainedLiftsWithTheirE1RMChange() throws {
    let tr = Today.liftTrends(S, "2026-11-24", weeks: 8, limit: 4)
    #expect(tr.map(\.id) == ["0025", "0043"])           // curl has one session only: no trend
    let bench = try #require(tr.first)
    #expect(bench.points.count == 3)
    #expect(bench.now == bench.points.last && bench.delta == bench.points.last! - bench.points.first!)
    #expect(bench.delta > 0)
  }

  @Test func bodyweightTrendIsTheLastWeeksChange() throws {
    let bw = try #require(Today.bodyweightTrend(S, "2026-11-24", weeks: 4))
    #expect(bw.now == 78.8)
    #expect(abs(bw.delta - (78.8 - 79.4)) < 1e-9)      // from the first weigh-in inside the four weeks
    #expect(Today.bodyweightTrend(.object([:]), "2026-11-24", weeks: 4) == nil)
  }

  @Test func theMonthGridMarksTrainingDaysAndStartsOnTheWeeksFirstDay() {
    let m = Today.monthDays(S, "2026-11-24")
    #expect(m.days.count == 30 && m.days.first?.iso == "2026-11-01")
    #expect(m.offset == 6)                              // 1 Nov 2026 is a Sunday; weeks start on Monday
    #expect(m.days.filter(\.trained).map(\.iso) == ["2026-11-02", "2026-11-09", "2026-11-20"])
    #expect(m.days.first { $0.today }?.iso == "2026-11-24")
  }

  @Test func whatGoesUpTodayComparesThePlanWithLastTime() throws {
    // The demo profile: every routine; whatever is listed must be planned heavier than its last session.
    let demo = try GymDocument(data: DocumentTests.fixture("demo-state"))
    let S = JSON.object(demo.raw)
    let ids = JS.arrayOf(S["routines"]).compactMap { $0["id"] }
    let up = Today.goesUp(S, ids)
    #expect(!up.isEmpty)
    for u in up { #expect(u.to > u.from && u.from > 0 && u.text.hasPrefix("+")) }
  }
}

@Suite struct BriefNextWeightTests {
  /// goesUp reads the next weight from the prescription alone; it must be the weight the planned entry would carry
  /// (Session.buildPlannedEntry's target), for every exercise of every routine, dumbbell meanings included.
  @Test func theNextWeightIsTheOneThePlannedEntryCarries() throws {
    var raw = try GymDocument(data: DocumentTests.fixture("demo-state")).raw
    // Every exercise logged "both bells together": the planned entry reads its history in that meaning.
    let allIds = JS.arrayOf(raw["routines"]).flatMap { JS.arrayOf($0["ex"]) }.map { JS.string($0["id"]) }
    raw["dbLoad"] = .object(Dictionary(allIds.map { ($0, JSON.object(["mode": .string("total")])) }, uniquingKeysWith: { a, _ in a }))
    for S in [JSON.object(try GymDocument(data: DocumentTests.fixture("demo-state")).raw), .object(raw)] {
      for r in JS.arrayOf(S["routines"]) {
        for cfg in JS.arrayOf(r["ex"]) {
          let planned = JS.number(Session.buildPlannedEntry(S, cfg, r)["target"]?["weight"])
          let quick = Today.nextWeight(S, cfg, r)
          #expect(planned == quick || (planned.isNaN && quick.isNaN), "\(JS.string(cfg["id"])): \(planned) vs \(quick)")
        }
      }
    }
  }
}

@Suite struct BriefSpeedTests {
  /// Home works these out on every draw: on the demo profile they must be quick (printed, for the record).
  @Test func homeNumbersAreQuick() throws {
    let S = JSON.object(try GymDocument(data: DocumentTests.fixture("demo-state")).raw)
    let ids = JS.arrayOf(S["routines"]).compactMap { $0["id"] }
    // The catalogue (1.2 MB) loads once, on first use: the app does that at launch, not on a Home draw. Measured
    // without it, goesUp is under a millisecond in Release; with it, the timing was the load, and flaky in Debug.
    _ = Catalog.shared["0025"]
    func time(_ name: String, _ f: () -> Void) -> Double {
      let t = Date(); f(); let ms = Date().timeIntervalSince(t) * 1000; print("brief \(name): \(String(format: "%.1f", ms)) ms"); return ms
    }
    let total = time("goesUp") { _ = Today.goesUp(S, ids) } + time("liftTrends") { _ = Today.liftTrends(S, "2026-11-24", weeks: 8, limit: 4) }
      + time("last+records") { _ = Today.lastSession(S, "2026-11-24"); _ = Today.recentRecords(S, limit: 3) }
      + time("month+week") { _ = Today.monthDays(S, "2026-11-24"); _ = Today.weekDays(S, "2026-11-24"); _ = Today.streakWeeks(S, "2026-11-24") }
    #expect(total < 50)
  }
}
