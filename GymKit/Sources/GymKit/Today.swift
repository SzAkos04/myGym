import Foundation

/// What today holds and how numbers read, for the Home and Workout screens.
public enum Today {
  /// The routines planned for a day (history.js effectiveRoutineIds, Rotation): a date override, the rotation's next
  /// session, the weekday's routines.
  public static func routineIds(_ S: JSON?, _ iso: String, today: String? = nil) -> [JSON] {
    Rotation.effectiveRoutineIds(S, iso, today: today ?? iso)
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
