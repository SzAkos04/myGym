import Foundation

/// The small numbers the Gym dark screens show around the workout: this week against the plan, the streak of
/// training weeks, the save bar's count and the line under a finished session.
extension Today {
  /// Workouts logged from the first day of this week (S.weekStart, Monday by default) up to `iso`, and how many
  /// weekdays the plan (S.week) puts a routine on.
  public static func week(_ S: JSON?, _ iso: String) -> (done: Int, planned: Int) {
    Rotation.weekTally(S, iso)   // queue.js weekTally: a pass counts each of its sessions once
  }


  public struct Day: Equatable, Sendable { public let iso: String; public let letter: String; public let trained, planned, today: Bool }

  /// This week day by day from its first day: whether a workout was logged, whether the plan (S.week) puts a
  /// routine on it, and which one is today. For Home's strip of dots.
  public static func weekDays(_ S: JSON?, _ iso: String) -> [Day] {
    guard let start = weekStartISO(S, iso).flatMap(Dates.noon) else { return [] }
    let logged = Set(JS.arrayOf(S["workouts"]).compactMap { $0["d"]?.string })
    let letters = ["S", "M", "T", "W", "T", "F", "S"]
    return (0..<7).map { k in
      let day = Dates.calendar.date(byAdding: .day, value: k, to: start)!
      let d = Dates.isoOf(day), wd = Dates.calendar.component(.weekday, from: day) - 1
      let raw = S["week"][String(wd)]
      let planned = raw.map { $0.array.map { !$0.isEmpty } ?? JS.truthy($0) } ?? false
      return Day(iso: d, letter: letters[wd], trained: logged.contains(d), planned: planned, today: d == iso)
    }
  }

  /// Weeks in a row with at least one workout, ending this week, or last week while this one has none yet.
  public static func streakWeeks(_ S: JSON?, _ iso: String) -> Int {
    let days = Set(JS.arrayOf(S["workouts"]).compactMap { $0["d"]?.string })
    guard var start = weekStartISO(S, iso).flatMap(Dates.noon) else { return 0 }
    func trained(_ from: Date) -> Bool {
      (0..<7).contains { days.contains(Dates.isoOf(Dates.calendar.date(byAdding: .day, value: $0, to: from)!)) }
    }
    if !trained(start) { start = Dates.calendar.date(byAdding: .day, value: -7, to: start)! }
    var n = 0
    while trained(start) { n += 1; start = Dates.calendar.date(byAdding: .day, value: -7, to: start)! }
    return n
  }

  /// The month card counts training days (two workouts on one day are one), and says so.
  public static func monthTally(_ days: [Day]) -> (text: String, accessibility: String) {
    let n = days.filter(\.trained).count
    return (Labels.count(n, "day", "days"), "Trained on \(Labels.count(n, "day", "days")) this month")
  }

  /// Every set of an exercise ticked (both sides of a per-side one): its card shows it is finished.
  public static func entryDone(_ e: JSON?) -> Bool {
    let sets = JS.arrayOf(e["sets"])
    return !sets.isEmpty && sets.allSatisfy { History.doneUnits($0) == History.setUnits($0) }
  }

  /// "8/22 sets": what the save bar of a running session says.
  public static func setsLabel(_ active: JSON?) -> String {
    "\(num(History.setsDone(active)))/\(num(History.setUnitsTotal(active?["entries"]))) sets"
  }

  /// "52 min · 22 sets" for a finished workout: minutes only when it has a start and an end at least half a minute apart, working sets only.
  public static func sessionLine(_ w: JSON?) -> String {
    let start = JS.number(w["start"]), end = JS.number(w["end"])
    let sets = History.workSetsDone(w)
    let setText = "\(num(sets)) \(sets == 1 ? "set" : "sets")"
    let mins = end > start ? Int(((end - start) / 60000).rounded()) : 0
    return mins > 0 ? "\(mins) min · \(setText)" : setText
  }

  private static func weekStartISO(_ S: JSON?, _ iso: String) -> String? {
    guard let day = Dates.noon(iso) else { return nil }
    let first = Dates.weekStartOf(S)
    let wd = Dates.calendar.component(.weekday, from: day) - 1
    return Dates.isoOf(Dates.calendar.date(byAdding: .day, value: -((wd - first + 7) % 7), to: day)!)
  }
}
