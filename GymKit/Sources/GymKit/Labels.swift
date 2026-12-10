import Foundation

/// How the web writes numbers and sets in English (lib/format.js fmtNum, lib/speed.js, history.js setLabel).
/// Held to the JavaScript by Parity/labels.json.
public enum Labels {
  /// "1 change", "2 changes": the number and the word it counts, agreeing.
  /// Home's banner: the log counts changes (a setting as much as a workout), so it says changes.
  public static func waitingBanner(_ n: Int) -> String { "\(count(n, "change", "changes")) not on the server yet" }
  public static func count(_ n: Int, _ one: String, _ many: String) -> String { "\(n) \(n == 1 ? one : many)" }

  /// `fmtNum`: rounded to one decimal (two with `decimals: 2`), thousands grouped: 1,234.5.
  /// `locale`: a number shown beside localized ones (History's volume), in the phone's decimal mark.
  public static func num(_ v: JSON?, decimals: Int = 1, locale: Locale = Locale(identifier: "en_US")) -> String {
    let p = decimals == 2 ? 100.0 : 10.0
    let x = JS.round(JS.number(v) * p) / p
    if x.isNaN { return "NaN" }
    if x.isInfinite { return x > 0 ? "∞" : "-∞" }
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = .decimal
    f.maximumFractionDigits = decimals
    f.roundingMode = .halfEven
    return f.string(from: NSNumber(value: x)) ?? JS.string(.num(x))
  }

  /// The English the app writes in, whatever the phone's region: "17.5".
  public static let posix = Locale(identifier: "en_US_POSIX")
  /// A typed or shown number in the phone's own decimal mark ("17,5" in Hungarian), up to two decimals, no grouping.
  public static func local(_ v: Double, _ locale: Locale) -> String {
    guard v.isFinite else { return "" }
    let f = NumberFormatter()
    f.locale = locale
    f.numberStyle = .decimal
    f.usesGroupingSeparator = false
    f.maximumFractionDigits = 2
    return f.string(from: NSNumber(value: v)) ?? String(v)
  }

  public static func speedUnitOf(_ S: JSON?) -> String {
    if let u = S["speedUnit"]?.string, u == "mph" || u == "kmh" { return u }
    return S["unit"] == .string("lb") ? "mph" : "kmh"
  }
  public static func toSpeed(_ kmh: Double, _ unit: String) -> Double { unit == "mph" ? JS.round(kmh / 1.609344 * 100) / 100 : kmh }
  public static func fmtSpeed(_ kmh: JSON?, _ unit: String?) -> String {
    let u = unit ?? "kmh"
    return "\(num(.num(toSpeed(JS.or0(kmh), u)))) \(u == "mph" ? "mph" : "km/h")"
  }

  static func effortTail(_ s: JSON?) -> String {
    let k: String? = !JS.isNullish(s["rir"]) ? "rir" : !JS.isNullish(s["rpe"]) ? "rpe" : nil
    guard let k else { return "" }
    return " (\(k.uppercased()) \(num(s[k])))"
  }

  /// One logged set in a line: "62.5×8", "60×8 F (RIR 2)", "+10 × 12", "0:45 · 10", "100×8 ↘ 80×6", "60×7+3+2",
  /// "L 15×8 · R –", "20 min @ 8 km/h".
  public static func setLabel(_ id: JSON?, _ s: JSON?, _ cfg: JSON? = nil, speedUnit: String? = nil) -> String {
    var c: Obj
    if JS.truthy(cfg) { c = JS.objectOf(cfg); c["id"] = JS.isNullish(cfg["id"]) ? id : cfg["id"] } else { c = [:]; c["id"] = id }
    let C: JSON = .object(c)
    var mode = History.modeOf(C)
    let gt0 = { (k: String) in JS.gt(s[k], 0) }
    if !JS.truthy(cfg) && !gt0("r") { if gt0("min") || gt0("speed") { mode = "cardio" } else if gt0("sec") { mode = "time" } }
    let explicit = ["reps", "time", "cardio"].contains(cfg["mode"]?.string ?? "")
    if !explicit && mode != "reps" && gt0("r") && !(gt0("min") || gt0("speed") || gt0("sec")) { mode = "reps" }
    if mode == "cardio" {
      let min = JS.truthy(s["min"]) ? JS.string(s["min"]) : "0"
      return "\(min) min @ \(fmtSpeed(JS.truthy(s["speed"]) ? s["speed"] : .number(0), speedUnit))"
        + (History.hasIncline(s) ? " · \(num(.num(JS.number(s["incline"]))))% incline" : "")
    }
    let fail = WorkoutModel.isFailureSet(s) ? " F" : ""
    if mode == "time" { return History.fmtSec(s["sec"]) + (gt0("w") ? " · \(num(s["w"]))" : "") + fail }
    let bw = History.isBw(C)
    let meaning = !bw && Dumbbells.bellsIn(C) == 2 ? Dumbbells.dbLoadOf(c["dbLoad"]) : nil
    let load = { (w: JSON?, reps: String) -> String in
      let wv: JSON? = JS.truthy(w) ? w : .number(0)
      if bw { return (JS.gt(w, 0) ? "+\(num(w)) × " : "") + reps }
      if meaning == "each" { return "\(num(wv)) each × \(reps)" }
      if meaning == "total" { return "\(num(wv)) total × \(reps)" }
      return "\(num(wv))×\(reps)"
    }
    let planned = c["intensifier"]?["type"] == .string("restpause")
    let repsOf = { (side: JSON?) -> String in
      let reps: JSON = JS.truthy(side["r"]) ? side["r"]! : .number(0)
      let bursts = WorkoutModel.clustersOf(side).map { JS.or0(Optional($0)["r"]) }.filter { $0 > 0 }
      let sum = bursts.reduce(0, +)
      let r = JS.number(reps)
      if bursts.isEmpty || sum > r || (planned && sum != r) { return JS.string(reps) }
      return (r > sum ? [r - sum] + bursts : bursts).map { JS.string(.num($0)) }.joined(separator: "+")
    }
    let oneSide = { (side: JSON?) -> String in
      let drops = WorkoutModel.dropsOf(side).filter { JS.or0(Optional($0)["r"]) > 0 }
      return load(side["w"], repsOf(side)) + drops.map { " ↘ " + load(.num(JS.or0(Optional($0)["w"])), JS.string(.num(JS.number(Optional($0)["r"])))) }.joined()
    }
    if WorkoutModel.isSideSet(s) {
      let partial = s["sides"]["L"]["done"] != s["sides"]["R"]["done"]
      return ["L", "R"].map { key in
        let side = s["sides"][key]
        return "\(key) " + (partial && !JS.truthy(side["done"]) ? "–" : oneSide(side) + effortTail(side))
      }.joined(separator: " · ") + fail
    }
    return oneSide(s) + fail + effortTail(s)
  }
}
