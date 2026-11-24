import Foundation

/// What today holds and how numbers read, for the Home and Workout screens.
public enum Today {
  /// The routines planned for a day (history.js effectiveRoutineIds without the coach queue, which the fork
  /// switches off): a per-date override (a routine id, or 'rest'), else the weekday's routines (S.week[0–6],
  /// Sunday = 0, a string or a list).
  /// ponytail: S.queue / S.rotation are not read yet; add with the Plan screen (queue.js, rotation.js).
  public static func routineIds(_ S: JSON?, _ iso: String) -> [JSON] {
    let routines = JS.arrayOf(S["routines"])
    let exists = { (id: JSON) in routines.contains { $0["id"] == id } }
    let ov = S["dayPlan"][iso]
    if ov == .string("rest") { return [] }
    if let ov, JS.truthy(ov), exists(ov) { return [ov] }
    guard let day = Dates.noon(iso) else { return [] }
    let wd = Dates.calendar.component(.weekday, from: day) - 1
    let raw = S["week"][String(wd)]
    let list: [JSON] = JS.truthy(raw) ? (raw!.array ?? [raw!]) : []
    return list.filter(exists)
  }

  /// `fmtNum` in English: at most one decimal, no trailing zero (62.5, 60).
  public static func num(_ n: Double, decimals: Int = 1) -> String {
    let p = decimals == 2 ? 100.0 : 10.0
    let v = JS.round(n * p) / p
    if v == v.rounded() { return String(Int64(v)) }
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
