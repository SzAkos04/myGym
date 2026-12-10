import Foundation

/// Home's briefing and progress tiles: the last session, recent records, the most trained
/// lifts' estimated 1RM over the last weeks, the bodyweight trend and the month's training days.
extension Today {
  public static func greeting(hour: Int) -> String {
    (4..<12).contains(hour) ? "Good morning" : (12..<18).contains(hour) ? "Good afternoon" : "Good evening"
  }

  public struct Last: Equatable, Sendable { public let name: String; public let daysAgo: Int; public let mins: Int; public let volume: Double; public let records: Int }

  /// The newest workout: its name, how long ago, how long it took, its volume and how many records it set.
  public static func lastSession(_ S: JSON?, _ iso: String) -> Last? {
    guard let w = JS.arrayOf(S["workouts"]).max(by: { History.workoutAt($0) < History.workoutAt($1) }) else { return nil }
    var days = 0
    if let now = Dates.noon(iso), let then = w["d"]?.string.flatMap(Dates.noon) { days = JS.int((now.timeIntervalSince(then) / 86400).rounded(), 0, 1_000_000_000) }
    return Last(name: JS.string(w["name"]), daysAgo: max(0, days), mins: History.durationMins(w),
                volume: JS.number(w["vol"]), records: JS.arrayOf(w["prs"]).count)
  }

  public struct Record: Equatable, Sendable { public let id: String; public let weight: Double }

  /// Records set lately, newest first, each exercise once, with the weight that set it.
  public static func recentRecords(_ S: JSON?, limit: Int) -> [Record] {
    var out: [Record] = []
    for w in JS.arrayOf(S["workouts"]).sorted(by: { History.workoutAt($0) > History.workoutAt($1) }) {
      for id in JS.arrayOf(w["prs"]).map(JS.string) where !out.contains(where: { $0.id == id }) {
        let e = JS.arrayOf(w["entries"]).first { JS.string($0["id"]) == id }
        out.append(Record(id: id, weight: History.bestWeightForEntry(e)))
        if out.count == limit { return out }
      }
    }
    return out
  }

  public struct Trend: Equatable, Sendable { public let id: String; public let now: Double; public let delta: Double; public let points: [Double] }

  /// The lifts trained most often in the last `weeks`, with their estimated 1RM per session over that time.
  /// A lift needs two sessions in the window to have a trend.
  public static func liftTrends(_ S: JSON?, _ iso: String, weeks: Int, limit: Int) -> [Trend] {
    guard let from = daysBefore(iso, weeks * 7) else { return [] }
    var count: [String: Int] = [:], order: [String] = []
    for w in JS.arrayOf(S["workouts"]) where (w["d"]?.string ?? "") >= from {
      for e in JS.arrayOf(w["entries"]) {
        let id = JS.string(e["id"])
        if count[id] == nil { order.append(id) }
        count[id, default: 0] += 1
      }
    }
    var out: [Trend] = []
    for id in order.sorted(by: { count[$0]! > count[$1]! }) {
      let pts = Session.e1rmSeries(S, .string(id)).filter { ($0["d"]?.string ?? "") >= from }
        .sorted { JS.number($0["t"]) < JS.number($1["t"]) }.map { JS.number($0["y"]) }
      guard pts.count >= 2 else { continue }
      out.append(Trend(id: id, now: pts.last!, delta: pts.last! - pts.first!, points: pts))
      if out.count == limit { break }
    }
    return out
  }

  /// Every day of `iso`'s month, and how many empty cells come before the 1st in a week that starts on S.weekStart.
  public static func monthDays(_ S: JSON?, _ iso: String) -> (offset: Int, days: [Day]) {
    guard let day = Dates.noon(iso), let range = Dates.calendar.range(of: .day, in: .month, for: day),
          let first = Dates.noon(String(iso.prefix(8)) + "01") else { return (0, []) }
    let logged = Set(JS.arrayOf(S["workouts"]).compactMap { $0["d"]?.string })
    let wd = Dates.calendar.component(.weekday, from: first) - 1
    let offset = (wd - Dates.weekStartOf(S) + 7) % 7
    let days = range.map { n -> Day in
      let d = Dates.isoOf(Dates.calendar.date(byAdding: .day, value: n - 1, to: first)!)
      return Day(iso: d, letter: "\(n)", trained: logged.contains(d), planned: false, today: d == iso)
    }
    return (offset, days)
  }

  private static func daysBefore(_ iso: String, _ n: Int) -> String? {
    Dates.noon(iso).map { Dates.isoOf(Dates.calendar.date(byAdding: .day, value: -n, to: $0)!) }
  }
}
