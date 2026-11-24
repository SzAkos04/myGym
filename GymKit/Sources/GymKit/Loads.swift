import Foundation

/// Port of lib/backoff.js: every work set one step lighter than the one before (26 → 24 → 22).
public enum Backoff {
  static func round1(_ v: Double) -> Double { JS.round(v * 10) / 10 }

  public static func isBackoff(_ cfg: JSON?) -> Bool {
    guard JS.truthy(cfg), cfg["backoff"] == .bool(true), Pyramid.modeOr(cfg) == "reps" else { return false }
    if let p = cfg["pyramid"]?.array, !p.isEmpty { return false }
    return cfg["intensifier"]["type"] != .string("restpause")
  }

  /// The weight of work set `k` (0 = the top set) below a top set of `top`.
  public static func backoffAt(_ top: JSON?, _ k: Double, _ step: JSON?) -> Double {
    let t = JS.or0(top), s = JS.or0(step)
    if !(t > 0) || !(s > 0) || !(k > 0) { return t }
    let raw = t - k * s
    let onGrid = abs(t - JS.round(t / s) * s) <= 0.1
    let v = onGrid ? round1(JS.round(raw / s) * s) : round1(raw)
    return JS.max(JS.min(t, s), v)
  }

  /// The step back-off sets use: the exercise's own (cfg.inc), else its default; 0 where they do not apply.
  public static func backoffStepOf(_ cfg: JSON?, _ unit: JSON?) -> JSON {
    if !isBackoff(cfg) || Exercises.isAssisted(cfg) { return .number(0) }
    return JS.gt(cfg["inc"], 0) ? cfg["inc"]! : .number(Exercises.defaultIncrement(cfg["id"], unit))
  }

  public static func backoffWeights(_ top: JSON?, _ n: JSON?, _ step: JSON?) -> [Double] {
    let count = JS.max(0, JS.number(n))
    guard count.isFinite, count >= 1 else { return [] }
    return (0..<Int(count)).map { backoffAt(top, Double($0), step) }
  }

  /// Steps the open work rows of a freshly built entry down from its first work row.
  public static func applyBackoff(_ rows: [JSON], _ step: JSON?) -> [JSON] {
    guard JS.gt(step, 0) else { return rows }
    let first = rows.first { !WorkoutModel.isWarmupRow($0) }
    let top = first.map { JS.or0($0["w"]) } ?? 0
    guard top > 0 else { return rows }
    var k = -1
    return rows.map { row in
      if WorkoutModel.isWarmupRow(row) { return row }
      k += 1
      if k == 0 { return row }
      let w = backoffAt(.number(top), Double(k), step)
      if WorkoutModel.isSideSet(row) {
        let side = { (s: JSON?) -> JSON in
          if JS.truthy(s["done"]) { return s ?? .null }
          var o = JS.objectOf(s); o["w"] = .num(w); return .object(o)
        }
        var r = JS.objectOf(row)
        r["sides"] = .object(["L": side(row["sides"]["L"]), "R": side(row["sides"]["R"])])
        return .object(WorkoutModel.syncSideAggregate(.object(r)))
      }
      if JS.truthy(row["done"]) { return row }
      var o = JS.objectOf(row); o["w"] = .num(w); return .object(o)
    }
  }
}

/// Port of lib/dumbbells.js: what a dumbbell weight means (each hand, both, as entered) and the bells you own.
public enum Dumbbells {
  static func tidy(_ w: Double) -> Double { JS.round(w * 1000) / 1000 }
  static func unitOf(_ S: JSON?) -> String { S["unit"] == .string("lb") ? "lb" : "kg" }
  static func isMap(_ v: JSON?) -> Bool { if case .object? = v { true } else { false } }
  static let bellEq: Set<String> = ["dumbbell", "kettlebell"]
  static let oneArm = try! NSRegularExpression(pattern: "\\b(one|single)[- ]?(arm|hand|handed)\\b", options: .caseInsensitive)
  static let eps = 1e-6

  public static func isBellEx(_ exOrId: JSON?) -> Bool { Exercises.exOf(exOrId)["eq"]?.string.map(bellEq.contains) ?? false }

  /// A stored meaning ('as' | 'each' | 'total'), or nil.
  public static func dbLoadOf(_ value: JSON?) -> String? {
    let m = isMap(value) ? value["mode"] : value
    guard let s = m?.string, s == "each" || s == "total" || s == "as" else { return nil }
    return s
  }

  /// The routine's own choice (cfg.dbLoad), else the exercise's default (S.dbLoad), else 'as'.
  public static func dbLoadFor(_ S: JSON?, _ cfgOrId: JSON?) -> String {
    let cfg: JSON? = cfgOrId?.string != nil ? .object(["id": cfgOrId!]) : (JS.truthy(cfgOrId) ? cfgOrId : .object([:]))
    return dbLoadOf(cfg["dbLoad"]) ?? dbLoadOf(S["dbLoad"][JS.string(cfg["id"])]) ?? "as"
  }

  public static func isOneArm(_ cfg: JSON?) -> Bool {
    if JS.truthy(cfg["side"]) { return true }
    let n = Exercises.exOf(cfg["id"])["n"]
    return Exercises.matches(oneArm, JS.truthy(n) ? JS.string(n) : "")
  }
  public static func bellsIn(_ cfg: JSON?) -> Double { isOneArm(cfg) ? 1 : 2 }

  public static func withMeaning(_ S: JSON?, _ cfg: JSON?, id: JSON? = nil) -> Obj {
    var c = JS.objectOf(cfg)
    let theId = id ?? cfg["id"]
    var withId = c; withId["id"] = theId
    let m = dbLoadFor(S, .object(withId.compactMapValues { $0 }))
    if m != "as" { c["dbLoad"] = .string(m) }
    return c
  }

  public static func entryDbLoad(_ entry: JSON?) -> String { dbLoadOf(entry["target"]["dbLoad"]) ?? "as" }
  static func cfgOfEntry(_ entry: JSON?) -> JSON {
    var o = JS.objectOf(entry["target"]); o["id"] = entry["id"]; return .object(o)
  }
  public static func volumeFactor(_ entry: JSON?) -> Double { entryDbLoad(entry) == "each" ? bellsIn(cfgOfEntry(entry)) : 1 }

  public static func meaningFactor(_ from: String?, _ to: String?, _ cfg: JSON?) -> Double {
    guard let from, let to, from != to, from != "as", to != "as" else { return 1 }
    let n = bellsIn(cfg)
    if n == 1 { return 1 }
    return from == "each" ? n : 1 / n
  }

  static func scaleRow(_ row: JSON, _ f: Double) -> JSON {
    guard case .object(var out) = row else { return row }
    if JS.number(row["w"]).isFinite, !JS.isNullish(row["w"]) { out["w"] = .num(tidy(JS.number(row["w"]) * f)) }
    if let drops = row["drops"]?.array {
      out["drops"] = .array(drops.map { d in
        guard case .object(var o) = d else { return d }
        o["w"] = .num(tidy(JS.or0(d["w"]) * f)); return .object(o)
      })
    }
    if case .object(let sides)? = row["sides"] { out["sides"] = .object(sides.mapValues { scaleRow($0, f) }) }
    return .object(out)
  }

  /// The entry with its weights read as `to` (a scaled copy, for comparing, never for storing).
  public static func entryAs(_ entry: JSON?, _ to: String?) -> JSON? {
    let f = meaningFactor(entryDbLoad(entry), to, cfgOfEntry(entry))
    if f == 1 { return entry }
    var out = JS.objectOf(entry)
    var target = JS.objectOf(entry["target"]); target["dbLoad"] = to.map(JSON.string) ?? .null
    out["target"] = .object(target)
    out["sets"] = .array(JS.arrayOf(entry["sets"]).map { scaleRow($0, f) })
    if JS.gt(entry["topW"], 0) { out["topW"] = .num(tidy(JS.number(entry["topW"]) * f)) }
    return .object(out)
  }

  public static func workoutAs(_ w: JSON?, _ exId: JSON?, _ to: String?) -> JSON? {
    guard let to, to != "as", let entries = w["entries"]?.array else { return w }
    var changed = false
    let next = entries.map { e -> JSON in
      guard e["id"] == exId else { return e }
      let n = entryAs(e, to) ?? .null
      if n != e { changed = true }
      return n
    }
    guard changed else { return w }
    var o = JS.objectOf(w); o["entries"] = .array(next); return .object(o)
  }

  /// The state with one exercise's history read as `to`; the state itself when nothing converts.
  public static func historyAs(_ S: JSON?, _ exId: JSON?, _ to: String?) -> JSON? {
    guard JS.truthy(S), let to, to != "as", let ws = S["workouts"]?.array else { return S }
    var changed = false
    let next = ws.map { w -> JSON in
      let n = workoutAs(w, exId, to) ?? .null
      if n != w { changed = true }
      return n
    }
    guard changed else { return S }
    var o = JS.objectOf(S); o["workouts"] = .array(next); return .object(o)
  }

  /// The meaning an exercise's history is read in: its own default, else the one it was last logged with.
  public static func currentDbLoad(_ S: JSON?, _ exId: JSON?) -> String {
    if let own = dbLoadOf(S["dbLoad"][JS.string(exId)]) { return own }
    let ws = S["workouts"]?.array ?? []
    for w in ws.reversed() {
      for e in (Optional(w)["entries"]?.array ?? []).reversed() where Optional(e)["id"] == exId && JS.truthy(Optional(e)["target"]["dbLoad"]) {
        return entryDbLoad(e)
      }
    }
    return "as"
  }

  /// Sorted, de-duplicated, positive weights out of anything list-shaped.
  public static func cleanWeights(_ list: JSON?) -> [Double] {
    var seen = Set<Double>()
    return (list?.array ?? []).map(JS.number).filter { $0.isFinite && $0 > 0 && $0 < 10000 }.map(tidy)
      .filter { seen.insert($0).inserted }.sorted()
  }
  public static func dumbbellsOf(_ S: JSON?) -> [Double] { cleanWeights(S["dumbbells"][unitOf(S)]["weights"]) }

  /// The loads this exercise can be done at with the bells you own; nil when the increment's grid decides.
  public static func ownedWeightsFor(_ S: JSON?, _ cfg: JSON?) -> [Double]? {
    guard Exercises.exOf(cfg["id"])["eq"] == .string("dumbbell") else { return nil }
    let bw = !JS.isNullish(cfg["bodyweight"]) ? JS.truthy(cfg["bodyweight"]) : Exercises.isBodyweightEq(cfg["id"])
    if bw { return nil }
    let ws = dumbbellsOf(S)
    if ws.isEmpty { return nil }
    return dbLoadFor(S, cfg) == "total" && bellsIn(cfg) == 2 ? ws.map { tidy($0 * 2) } : ws
  }

  public static func ownedUp(_ ws: [Double]?, _ w: JSON?, _ n: Int = 1) -> Double? {
    let above = (ws ?? []).filter { $0 > JS.or0(w) + eps }
    if above.isEmpty || n < 1 { return nil }   // JS: above[-1] is undefined
    return above[Swift.min(n, above.count) - 1]
  }
  public static func ownedDown(_ ws: [Double]?, _ w: JSON?) -> Double? {
    (ws ?? []).filter { $0 < JS.or0(w) - eps }.last
  }
  public static func ownedFloor(_ ws: [Double]?, _ x: Double) -> Double {
    let list = ws ?? []
    return list.filter { $0 <= x + eps }.last ?? list.first ?? 0
  }
  public static func stepOwned(_ ws: [Double]?, _ v: JSON?, _ dir: Double) -> Double {
    (dir > 0 ? ownedUp(ws, v) : ownedDown(ws, v)) ?? JS.or0(v)
  }
  /// The owned weight nearest `w × factor` that is lighter than `w`, the heavier of two equally near.
  public static func ownedDeload(_ ws: [Double]?, _ w: Double, _ factor: Double) -> Double {
    let below = (ws ?? []).filter { $0 < w - eps }
    guard var best = below.first else { return w }
    let ideal = w * factor
    for x in below where abs(x - ideal) < abs(best - ideal) - eps || (abs(x - ideal) <= abs(best - ideal) + eps && x > best) { best = x }
    return best
  }
  /// The owned weights either side of an ideal load, never above `max` (or at it, when `strict`).
  public static func ownedAround(_ ideal: Double, _ ws: [Double]?, _ max: Double, _ strict: Bool) -> [Double] {
    guard ideal > 0, max > 0 else { return [] }
    let ok = (ws ?? []).filter { $0 > 0 && $0 <= max + 1e-9 && (!strict || $0 < max - 1e-9) }
    let low = ok.filter { $0 <= ideal + eps }.last
    let high = ok.first { $0 >= ideal - eps }
    return Array(Set([low, high].compactMap { $0 })).sorted()
  }
}
