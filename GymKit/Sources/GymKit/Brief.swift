import Foundation

/// Home's briefing and progress tiles: what goes up today, the last session, recent records, the most trained
/// lifts' estimated 1RM over the last weeks, the bodyweight trend and the month's training days.
extension Today {
  public static func greeting(hour: Int) -> String {
    (4..<12).contains(hour) ? "Good morning" : (12..<18).contains(hour) ? "Good afternoon" : "Good evening"
  }

  public struct Up: Equatable, Sendable { public let id: String; public let from, to: Double; public let text: String }

  /// The weighted exercises of these routines that are planned heavier than their last session ("+5 kg → 75").
  /// The weight an exercise is set to next time: what Session.buildPlannedEntry puts in its target (`plan.weight`,
  /// else the plan's own), read in the meaning its dumbbell weights are logged in, without building its rows.
  /// About ten times cheaper per exercise, which Home pays on every draw.
  public static func nextWeight(_ S: JSON?, _ cfg: JSON?, _ routine: JSON?) -> Double {
    let st = Dumbbells.historyAs(S, cfg["id"], Dumbbells.dbLoadFor(S, cfg))
    let plan = Progression.nextPrescription(st, cfg, routine)
    return JS.number(JS.isNullish(plan["weight"]) ? cfg["weight"] : plan["weight"])
  }

  public static func goesUp(_ S: JSON?, _ routineIds: [JSON]) -> [Up] {
    let unit = S["unit"]?.string ?? "kg"
    var out: [Up] = []
    for r in JS.arrayOf(S["routines"]) where routineIds.contains(r["id"] ?? .null) {
      for cfg in JS.arrayOf(r["ex"]) where History.modeOf(cfg) == "reps" {
        let to = nextWeight(S, cfg, r)
        guard let last = History.lastEntryFor(S, cfg["id"], r["id"]) else { continue }
        let from = History.bestWeightForEntry(.object(last))
        guard from > 0, to > from, !out.contains(where: { $0.id == JS.string(cfg["id"]) }) else { continue }
        out.append(Up(id: JS.string(cfg["id"]), from: from, to: to, text: "+\(num(to - from)) \(unit) → \(num(to))"))
      }
    }
    return out
  }

  public struct Last: Equatable, Sendable { public let name: String; public let daysAgo: Int; public let mins: Int; public let volume: Double; public let records: Int }

  /// The newest workout: its name, how long ago, how long it took, its volume and how many records it set.
  public static func lastSession(_ S: JSON?, _ iso: String) -> Last? {
    guard let w = JS.arrayOf(S["workouts"]).max(by: { History.workoutAt($0) < History.workoutAt($1) }) else { return nil }
    let start = JS.number(w["start"]), end = JS.number(w["end"])
    var days = 0
    if let now = Dates.noon(iso), let then = w["d"]?.string.flatMap(Dates.noon) { days = Int((now.timeIntervalSince(then) / 86400).rounded()) }
    return Last(name: JS.string(w["name"]), daysAgo: max(0, days), mins: end > start ? Int(((end - start) / 60000).rounded()) : 0,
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

  /// The weigh-ins of the last `weeks`: the latest and its change since the first of them.
  public static func bodyweightTrend(_ S: JSON?, _ iso: String, weeks: Int) -> Trend? {
    guard let from = daysBefore(iso, weeks * 7) else { return nil }
    let pts = JS.arrayOf(S["bodyweight"]).filter { ($0["d"]?.string ?? "") >= from && ($0["d"]?.string ?? "") <= iso && JS.number($0["w"]) > 0 }
      .sorted { JS.string($0["d"]) < JS.string($1["d"]) }.map { JS.number($0["w"]) }
    guard let last = pts.last else { return nil }
    return Trend(id: "bodyweight", now: last, delta: last - pts.first!, points: pts)
  }

  /// Every day of `iso`'s month, and how many empty cells come before the 1st in a week that starts on S.weekStart.
  public static func monthDays(_ S: JSON?, _ iso: String) -> (offset: Int, days: [Day]) {
    guard let day = Dates.noon(iso), let range = Dates.calendar.range(of: .day, in: .month, for: day),
          let first = Dates.noon(String(iso.prefix(8)) + "01") else { return (0, []) }
    let logged = Set(JS.arrayOf(S["workouts"]).compactMap { $0["d"]?.string })
    let wd = Dates.calendar.component(.weekday, from: first) - 1
    let offset = (wd - Int(S["weekStart"]?.number ?? 1) + 7) % 7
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
