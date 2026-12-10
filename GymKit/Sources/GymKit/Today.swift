import Foundation

/// What today holds and how numbers read, for the Home and Workout screens.
public enum Today {
  /// The routines planned for a day (history.js effectiveRoutineIds, Rotation): a date override, the rotation's next
  /// session, the weekday's routines.
  public static func routineIds(_ S: JSON?, _ iso: String, today: String? = nil) -> [JSON] {
    Rotation.effectiveRoutineIds(S, iso, today: today ?? iso)
  }

  /// Home's Start card: what is scheduled today (`today`), the cycle's next session when that is today's (`cycle`),
  /// or, before a new round's first day, its first session with that day (`waiting`): to start early if you want,
  /// which counts for the new round. nil when nothing is next (a rest day, a weekly rest day, an empty loop).
  public enum CardKind: Sendable, Equatable { case today, cycle, waiting(String) }
  public struct StartCard: Equatable {
    public let ids: [JSON], kind: CardKind
    public init(ids: [JSON], kind: CardKind) { self.ids = ids; self.kind = kind }
  }
  public static func startCard(_ S: JSON?, _ today: String) -> StartCard? {
    let planned = routineIds(S, today)
    if !planned.isEmpty {
      let q = Rotation.queueNext(S, today, today)
      return StartCard(ids: planned, kind: q.map { planned.contains($0) } == true ? .cycle : .today)
    }
    guard let up = upNext(S, today), let v = Rotation.queueView(S, today) else { return nil }
    return StartCard(ids: [up], kind: v.waiting ? .waiting(v.startsOn) : .cycle)
  }

  /// A cyclic split's next routine, for Home when today holds none: the pass's next session, on its first day if
  /// that is later (a finished pass starts the next one the day after). nil on a weekly plan, or on a date made a
  /// rest day (dayPlan).
  public static func upNext(_ S: JSON?, _ today: String) -> JSON? {
    guard Rotation.scheduleModeOf(S) == "rotation", S["dayPlan"][today] != .string("rest"), let q = Rotation.queueOf(S) else { return nil }
    let starts = q["startsOn"]?.string ?? today
    return Rotation.queueNext(S, today > starts ? today : starts, today)
  }


  /// `fmtNum` in English: at most one decimal, no trailing zero (62.5, 60).
  public static func num(_ n: Double, decimals: Int = 1) -> String {
    let p = decimals == 2 ? 100.0 : 10.0
    let v = JS.round(n * p) / p
    if !v.isFinite { return v.isNaN ? "NaN" : v > 0 ? "∞" : "-∞" }
    if v == v.rounded(), abs(v) < 1e15 { return String(Int64(v)) }   // past Int64 it would trap
    var s = String(format: "%.\(decimals)f", v)
    while s.hasSuffix("0") { s.removeLast() }
    return s
  }

  /// An exercise's name as the list shows it ("Barbell Bench Press"); the id when the catalogue does not know it.
  public static func exerciseName(_ id: JSON?) -> String {
    guard let ex = id.flatMap({ Catalog.shared[JS.string($0)] }), let n = ex["n"]?.string, !n.isEmpty else { return "Unknown exercise" }
    return n.prefix(1).uppercased() + n.dropFirst()
  }
}

extension Today {
  /// One exercise of a template's preview: as starting it builds it (Session.buildCombinedEntries, the order it runs
  /// in, a timed L/R pair one set), its warm-ups, working sets and target.
  public struct PreviewItem: Equatable, Sendable {
    public let name: String, warm: Int, work: Int, target: String
    public var line: String {
      let w = warm > 0 ? Labels.count(warm, "warm-up", "warm-ups") + " · " : ""
      return "\(w)\(Labels.count(work, "set", "sets"))\(target.isEmpty ? "" : " × \(target)")"
    }
  }
  public static func routinePreview(_ S: JSON, _ rid: JSON, unit: String) -> [PreviewItem] {
    Session.buildCombinedEntries(S, .array([rid])).entries.map { e in
      let rows = JS.arrayOf(e["sets"])
      let u = RoutineUpdate.units(rows)
      let f = firstWork(e)
      let target: String
      switch History.modeOf(e["target"]) {
      case "cardio": target = "\(num(f.min)) min"
      case "time": target = History.fmtSec(.num(f.sec)) + (f.perSide ? " each side" : "")
      default: target = (f.r.isFinite && f.r > 0 ? "\(num(f.r))" : "") + (f.w > 0 ? " @ \(num(f.w)) \(unit)" : "")
      }
      return PreviewItem(name: exerciseName(e["id"]), warm: u.warm, work: u.work, target: target)
    }
  }

  /// What a built entry's first working row starts at: Home and the preview show the rows the workout will open
  /// with (the plan, or with "start from last time" last time's set), not the plan's numbers. A per-side set: its
  /// left side; a timed pair: its left row.
  public static func firstWork(_ e: JSON?) -> (w: Double, r: Double, sec: Double, min: Double, perSide: Bool) {
    let row = JS.arrayOf(e["sets"]).first { !WorkoutModel.isWarmupRow($0) }
    let one = WorkoutModel.isSideSet(row) ? row["sides"]["L"] : row
    let timedSide = row["side"] != nil && row["side"] != .null
    return (JS.number(one["w"]), JS.number(one["r"]), JS.number(row["sec"] ?? .number(45)), JS.number(row["min"] ?? .number(20)),
            WorkoutModel.isSideSet(row) || timedSide)
  }
}
