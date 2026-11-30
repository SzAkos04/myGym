import Foundation

/// frontend/src/lib/units.js: a profile's weights converted between kg and lb, rounded as the web rounds each kind
/// (a loadable weight to 0.5 lb / 0.25 kg, a body weight to 0.1). The sync uses it when an operation written in one
/// unit reaches a document the web has switched to the other.
public enum Units {
  static let lbPerKg = 2.2046226218

  /// convertWeight
  public static func weight(_ value: JSON?, _ from: JSON, _ to: JSON) -> JSON? {
    guard from != to, let value, !JS.isNullish(value), value != .string(""), JS.number(value).isFinite else { return value }
    let v = JS.number(value)
    return to == .string("lb") ? .num(JS.round(v * lbPerKg * 2) / 2) : .num(JS.round(v / lbPerKg * 4) / 4)
  }

  /// convertBodyWeight
  public static func bodyWeight(_ value: JSON?, _ from: JSON, _ to: JSON) -> JSON? {
    guard from != to, let value, !JS.isNullish(value), value != .string(""), JS.number(value).isFinite else { return value }
    let v = JS.number(value)
    return .num(JS.round((to == .string("lb") ? v * lbPerKg : v / lbPerKg) * 10) / 10)
  }

  static func set(_ s: JSON?, _ from: JSON, _ to: JSON) -> JSON? {
    guard case .object(var out)? = s else { return s }
    if WorkoutModel.isSideSet(s) {
      var sides: Obj = [:]
      sides["L"] = set(s?["sides"]?["L"], from, to)
      sides["R"] = set(s?["sides"]?["R"], from, to)
      out["sides"] = .object(sides)
      return .object(WorkoutModel.syncSideAggregate(.object(out)))
    }
    if !JS.isNullish(out["w"]) { out["w"] = weight(out["w"], from, to) }
    if let drops = out["drops"]?.array {
      out["drops"] = .array(drops.map { d in var o = JS.objectOf(d); o["w"] = weight(d["w"], from, to); return .object(o) })
    }
    return .object(out)
  }

  static func target(_ cfg: JSON?, _ from: JSON, _ to: JSON) -> JSON? {
    guard case .object(var out)? = cfg else { return cfg }
    if !JS.isNullish(out["weight"]) { out["weight"] = weight(out["weight"], from, to) }
    if JS.number(out["inc"]) > 0 && (JS.isNullish(out["mode"]) || out["mode"] == .string("reps")) { out["inc"] = weight(out["inc"], from, to) }
    if let warm = out["warmup"]?.array {
      out["warmup"] = .array(warm.map { w in
        guard JS.truthy(w), !JS.isNullish(w["weight"]) else { return w }
        var o = JS.objectOf(w); o["weight"] = weight(w["weight"], from, to); return .object(o)
      })
    }
    if let pw = out["pyramidWeight"]?.array {
      out["pyramidWeight"] = .array(pw.map { JS.number($0) > 0 ? weight($0, from, to) ?? .null : $0 })
    }
    return .object(out)
  }

  static func barWeights(_ bw: JSON?, _ from: JSON, _ to: JSON) -> Obj {
    var out: Obj = [:]
    for (id, v) in JS.objectOf(bw) {
      guard case .number(let n) = v, n.isFinite, n >= 0 else { continue }
      if n == 0 { out[id] = .num(0); continue }
      let eq = Catalog.shared[id]?["eq"]
      if JS.truthy(eq), Exercises.defaultBarWeight(eq, from) == n { continue }
      let c = weight(v, from, to)
      if JS.truthy(eq), let c, Exercises.defaultBarWeight(eq, to) == JS.number(c) { continue }
      out[id] = c
    }
    return out
  }

  static func entry(_ e: JSON?, _ from: JSON, _ to: JSON) -> JSON? {
    guard case .object(var out)? = e else { return e }
    if !JS.isNullish(out["topW"]) { out["topW"] = weight(out["topW"], from, to) }
    if JS.truthy(out["target"]) { out["target"] = target(out["target"], from, to) }
    if JS.truthy(out["planned"]) { out["planned"] = target(out["planned"], from, to) }
    if let sets = out["sets"]?.array { out["sets"] = .array(sets.map { set($0, from, to) ?? .null }) }
    return .object(out)
  }

  static func session(_ s: JSON?, _ from: JSON, _ to: JSON) -> JSON {
    var out = JS.objectOf(s)
    let entries = (JS.truthy(s?["entries"]) ? JS.arrayOf(s?["entries"]) : []).map { entry($0, from, to) ?? .null }
    out["entries"] = .array(entries)
    if !JS.isNullish(out["bw"]) { out["bw"] = bodyWeight(out["bw"], from, to) }
    if case .number(let v)? = out["vol"], v.isFinite {
      out["vol"] = .num(History.workoutVolume(.object(["entries": .array(entries.filter { $0["sets"]?.array != nil })])))
    }
    return .object(out)
  }

  /// convertStateUnit: every weight of `S` in `to`, and `unit` set to it.
  public static func convertState(_ S: Obj, to: JSON) -> Obj {
    let from = JS.truthy(S["unit"]) ? S["unit"]! : .string("kg")
    guard from != to else { return S }
    var out = S
    out["unit"] = to
    if let b = S["bodyweight"]?.array {
      out["bodyweight"] = .array(b.map { x in var o = JS.objectOf(x); o["w"] = bodyWeight(x["w"], from, to); return .object(o) })
    }
    if !JS.isNullish(S["targetW"]) { out["targetW"] = bodyWeight(S["targetW"], from, to) }
    if JS.truthy(S["exWeights"]) {
      out["exWeights"] = .object(JS.objectOf(S["exWeights"]).mapValues { v in
        if case .object(var o) = v { o["w"] = weight(v["w"], from, to); return .object(o) }
        return weight(v, from, to) ?? .null
      })
    }
    if JS.truthy(S["barWeights"]) { out["barWeights"] = .object(barWeights(S["barWeights"], from, to)) }
    if let rs = S["routines"]?.array {
      out["routines"] = .array(rs.map { r in
        var o = JS.objectOf(r)
        o["ex"] = .array((JS.truthy(r["ex"]) ? JS.arrayOf(r["ex"]) : []).map { target($0, from, to) ?? .null })
        return .object(o)
      })
    }
    if let ws = S["workouts"]?.array { out["workouts"] = .array(ws.map { session($0, from, to) }) }
    if JS.truthy(S["active"]) { out["active"] = session(S["active"], from, to) }
    return out
  }

  /// The unit a document's weights are in (the web's DEF: kg).
  public static func of(_ S: Obj) -> JSON { JS.truthy(S["unit"]) ? S["unit"]! : .string("kg") }
}
