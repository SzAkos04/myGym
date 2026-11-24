import Foundation

/// Port of frontend/src/lib/plates.js: the plates you own, what goes on each side of the bar, and the grid a
/// drop-set's drops land on.
public enum Plates {
  public static let sizes: [String: [Double]] = ["kg": [25, 20, 15, 10, 5, 2.5, 1.25, 0.5], "lb": [45, 35, 25, 15, 10, 5, 2.5, 1.25]]
  static let uncommon: [String: Set<Double>] = ["kg": [0.5], "lb": [15, 1.25]]
  public static let defaultPairs = 6.0
  static let singleEq: Set<String> = ["weighted", "sled machine"]

  /// `num`: a finite number as it is, anything else `Number(v) || 0`.
  static func num(_ v: JSON?) -> Double { if case .number(let n)? = v, n.isFinite { return n }; return JS.or0(v) }
  static func unitOf(_ S: JSON?) -> String { S["unit"] == .string("lb") ? "lb" : "kg" }
  static func sizesOf(_ entry: JSON?) -> [(String, JSON)] {
    guard case .object(let o)? = entry else { return [] }
    return o.filter { JS.number(string: $0.key) > 0 }.map { ($0.key, $0.value) }
  }

  public static func ownsPlates(_ S: JSON?) -> Bool { !sizesOf(S["plates"][unitOf(S)]).isEmpty }

  public struct Pair: Equatable, Sendable { public let w: Double; public let n: Double }

  /// The plate pairs this profile owns for its unit, heaviest first (6 of each common size when it has not said).
  public static func inventoryFor(_ S: JSON?) -> [Pair] {
    let unit = unitOf(S)
    let own = sizesOf(S["plates"][unit])
    var out: [Pair] = []
    if !own.isEmpty {
      // Object.entries order: integer keys ascending, then the rest as written (sort ties keep it).
      let ordered = own.sorted { a, b in
        let ai = Int(a.0).map { String($0) == a.0 } ?? false, bi = Int(b.0).map { String($0) == b.0 } ?? false
        if ai != bi { return ai }
        return ai ? Int(a.0)! < Int(b.0)! : a.0 < b.0
      }
      for (k, v) in ordered {
        let w = JS.number(string: k), n = num(v).rounded(.down)
        if w > 0 && n > 0 { out.append(Pair(w: w, n: n)) }
      }
    } else {
      for w in sizes[unit]! where !uncommon[unit]!.contains(w) { out.append(Pair(w: w, n: defaultPairs)) }
    }
    return stableSorted(out) { $0.w > $1.w }
  }

  static func stableSorted<T>(_ xs: [T], by less: (T, T) -> Bool) -> [T] {
    xs.enumerated().sorted { less($0.element, $1.element) || (!less($1.element, $0.element) && $0.offset < $1.offset) }.map(\.element)
  }

  public static func loadKindOf(_ value: JSON?) -> String? {
    let k: JSON? = { if case .object = value { return value["kind"] }; return value }()
    guard let s = k?.string, ["pairs", "single", "pulley", "none"].contains(s) else { return nil }
    return s
  }

  /// The plates for one side, fewest first: the heaviest-first greedy pick when it fits exactly, else the
  /// exact fit with fewest plates (or the closest under). Quarter-unit integers, so 1.25 is exact.
  public static func plateStack(_ weight: JSON?, _ inv: [Pair]?) -> (plates: [Double], missing: Double) {
    let Q = 4.0
    let q = { (w: Double) in Int(JS.round(w * Q)) }
    let requested = JS.max(0, num(weight))
    let target = Int((requested * Q).rounded(.down))
    if target == 0 { return ([], requested) }
    let items = stableSorted((inv ?? []).filter { $0.w > 0 && $0.n > 0 }) { $0.w > $1.w }
    var greedy: [Double] = []
    var left = target
    for p in items {
      let unit = q(p.w)
      guard unit > 0 else { continue }
      var k = Int(Swift.min(p.n, Double(left / unit)))
      while k > 0 { greedy.append(p.w); left -= unit; k -= 1 }
    }
    let all = items.reduce(0) { $0 + q($1.w) * Int($1.n) }
    if left == 0 || target >= all { return (greedy, requested - Double(target - left) / Q) }
    let n = items.count, INF = 1_000_000_000
    var f = Array(repeating: Array(repeating: INF, count: target + 1), count: n + 1)
    f[n][0] = 0
    for i in stride(from: n - 1, through: 0, by: -1) {
      let unit = q(items[i].w), cap = Int(items[i].n)
      for s in 0...target {
        var best = f[i + 1][s]
        var k = 1
        while k <= cap && k * unit <= s { let v = f[i + 1][s - k * unit]; if v + k < best { best = v + k }; k += 1 }
        f[i][s] = best
      }
    }
    var sum = target
    while sum > 0 && f[0][sum] >= INF { sum -= 1 }
    var plates: [Double] = []
    var s = sum
    for i in 0..<n {
      let unit = q(items[i].w), cap = Int(items[i].n)
      var k = Swift.min(cap, s / unit)
      while k >= 0 {
        if f[i + 1][s - k * unit] + k == f[i][s] {
          plates.append(contentsOf: Array(repeating: items[i].w, count: k))
          s -= k * unit
          break
        }
        k -= 1
      }
    }
    return (plates, requested - Double(sum) / Q)
  }

  /// What changes between two stacks: plates to take off and to put on, heaviest first.
  public static func plateDelta(_ prev: [Double], _ next: [Double]) -> (strip: [Double], add: [Double]) {
    func count(_ a: [Double]) -> [(Double, Int)] {
      var order: [Double] = [], m: [Double: Int] = [:]
      for w in a { if m[w] == nil { order.append(w) }; m[w, default: 0] += 1 }
      return order.map { ($0, m[$0]!) }
    }
    let a = count(prev), b = count(next)
    let bm = Dictionary(uniqueKeysWithValues: b), am = Dictionary(uniqueKeysWithValues: a)
    var strip: [Double] = [], add: [Double] = []
    for (w, n) in a where n - (bm[w] ?? 0) > 0 { strip += Array(repeating: w, count: n - (bm[w] ?? 0)) }
    for (w, n) in b where n - (am[w] ?? 0) > 0 { add += Array(repeating: w, count: n - (am[w] ?? 0)) }
    return (strip.sorted(by: >), add.sorted(by: >))
  }

  /// How a weight goes on: 'pairs' (a bar), 'single' (a belt, a sled), 'pulley', or 'none'.
  public static func loadKindFor(_ S: JSON?, _ cfgOrId: JSON?) -> String {
    let cfg: JSON? = cfgOrId?.string != nil ? .object(["id": cfgOrId!]) : (JS.truthy(cfgOrId) ? cfgOrId : .object([:]))
    let ex = Exercises.exOf(cfg["id"])
    if let own = loadKindOf(S["loadKind"][JS.string(cfg["id"])]) { return own }
    if Exercises.usesBar(ex) { return "pairs" }
    if ex["eq"] == .string("band") || ex["eq"] == .string("resistance band") { return "none" }
    if (ex["eq"]?.string.map(singleEq.contains) ?? false) || History.isBw(cfg) { return "single" }
    return "none"
  }

  public static func baseWeightFor(_ S: JSON?, _ exOrId: JSON?) -> Double {
    let ex = Exercises.exOf(exOrId)
    guard JS.truthy(ex) else { return 0 }
    if case .number(let own)? = S["barWeights"][JS.string(ex["id"])], own >= 0 { return own }
    return Exercises.defaultBarWeight(ex["eq"], S["unit"]) ?? 0
  }

  public struct Load: Equatable, Sendable {
    public let kind: String, barOnly: Bool, perSide: Double, plates: [Double], missing: Double
    public var stack: Double? = nil
  }

  /// One row's loading: the plates per side (or the stack on a pulley), what cannot be made up from what you own.
  public static func rowLoad(_ kind: String, _ weight: JSON?, _ base: JSON?, _ inv: [Pair]?) -> Load? {
    guard kind == "pairs" || kind == "single" || kind == "pulley" else { return nil }
    let w = num(weight)
    guard w > 0 else { return nil }
    if kind == "pulley" { return Load(kind: kind, barOnly: false, perSide: 0, plates: [], missing: 0, stack: JS.round(w * 2 * 100) / 100) }
    let b = JS.max(0, num(base))
    if w <= b { return Load(kind: kind, barOnly: true, perSide: 0, plates: [], missing: 0) }
    let perSide = JS.round(((w - b) / (kind == "pairs" ? 2 : 1)) * 100) / 100
    let stock = kind == "single" ? inv?.map { Pair(w: $0.w, n: $0.n * 2) } : inv
    let (plates, missing) = plateStack(.num(perSide), stock)
    return Load(kind: kind, barOnly: false, perSide: perSide, plates: plates, missing: missing)
  }

  /// Where a drop-set's drops land: the bells you own, the plates you own, or the exercise's step.
  public enum Grid { case fn((Double) -> Double), step(Double) }
  public static func dropGrid(_ S: JSON?, _ cfg: JSON?) -> Grid {
    if let owned = Dumbbells.ownedWeightsFor(S, cfg) { return .fn { Dumbbells.ownedFloor(owned, $0) } }
    let kind = loadKindFor(S, cfg)
    if ownsPlates(S) && (kind == "pairs" || kind == "single") {
      let base = baseWeightFor(S, cfg["id"])
      let inv = inventoryFor(S)
      let per = kind == "pairs" ? 2.0 : 1.0
      return .fn { w in
        if w <= base { return base > 0 ? base : w }
        let l = rowLoad(kind, .num(w), .num(base), inv)!
        return base + per * JS.max(0, l.perSide - l.missing)
      }
    }
    return .step(Progression.weightIncrement(cfg, .string(S["unit"] == .string("lb") ? "lb" : "kg")))
  }
}
