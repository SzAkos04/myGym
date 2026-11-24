import Foundation

/// Port of lib/rep-range.js: the two bounds of double progression.
public enum RepRange {
  public static func normalizeRepRange(_ reps: JSON?, _ repsMin: JSON?, stride: JSON? = nil) -> Obj {
    let st = stride.flatMap(\.number) ?? 1
    let step = st == st.rounded() && st > 0 ? st : 1
    let upper = align(positiveInt(reps, 10), step)
    let lower = align(positiveInt(repsMin, Swift.max(1, upper - 2)), step)
    return lower >= upper
      ? ["reps": .num(lower + step), "repsMin": .num(lower)]
      : ["reps": .num(upper), "repsMin": .num(lower)]
  }
  static func align(_ value: Double, _ stride: Double) -> Double { Swift.max(stride, (value / stride).rounded(.up) * stride) }
  static func positiveInt(_ value: JSON?, _ fallback: Double) -> Double {
    let n = JS.number(value)
    return n.isFinite && n > 0 ? Swift.max(1, JS.round(n)) : fallback
  }
}

/// Port of lib/pyramid.js: a work set's own target reps (and optionally weight and rest), 'max' for AMRAP.
public enum Pyramid {
  public static let max = "max"
  public static let maxSets = 10

  public static func isPyramid(_ cfg: JSON?) -> Bool {
    guard JS.truthy(cfg), let p = cfg["pyramid"]?.array, !p.isEmpty else { return false }
    return modeOr(cfg) == "reps"
  }
  /// `cfg.mode || 'reps'`, compared as a string.
  static func modeOr(_ cfg: JSON?) -> String { JS.truthy(cfg["mode"]) ? (cfg["mode"]?.string ?? "\u{0}") : "reps" }

  public static func normalizePyramid(_ list: JSON?, stride: Double = 1) -> [JSON] {
    guard let xs = list?.array else { return [] }
    var out: [JSON] = []
    for v in xs {
      if v == .string(max) { out.append(v) }
      else if v != .null, v != .string(""), JS.number(v).isFinite {
        let n = Swift.max(1, JS.round(JS.number(v)))
        out.append(.num((n / stride).rounded(.up) * stride))
      }
    }
    return Array(out.prefix(maxSets))
  }

  public static func pyramidFromFlat(_ cfg: JSON?) -> [JSON] {
    let r = JS.round(JS.number(cfg["sets"]))
    let n = Swift.max(1, Swift.min(Double(maxSets), r.isNaN || r == 0 ? 1 : r))
    let reps = JS.truthy(cfg["reps"]) ? cfg["reps"]! : .number(10)
    return Array(repeating: reps, count: Int(n))
  }

  public static func flatFromPyramid(_ list: [JSON]) -> Obj {
    let first = list.first { if case .number = $0 { true } else { false } }
    return ["sets": .num(Double(list.count)), "reps": JS.truthy(first) ? first! : .number(10)]
  }

  public static func pyramidLabel(_ list: [JSON]) -> String {
    list.map { $0 == .string(max) ? "Max" : JS.string($0) }.joined(separator: " · ")
  }

  public static func pyramidTargetAt(_ list: [JSON], _ i: Int) -> JSON? {
    i < list.count ? (i >= 0 ? list[i] : nil) : list.last
  }

  public static func normalizePyramidRest(_ rest: JSON?, _ length: Int) -> [Double] {
    let src = rest?.array ?? []
    let out = (0..<Swift.max(0, length)).map { i -> Double in
      let r = JS.round(JS.number(i < src.count ? src[i] : nil))
      return Swift.max(0, r.isNaN || r == 0 ? 0 : r)
    }
    return out.contains { $0 > 0 } ? out : []
  }

  public static func normalizePyramidWeight(_ weights: JSON?, _ length: Int) -> [Double] {
    let src = weights?.array ?? []
    let out = (0..<Swift.max(0, length)).map { i -> Double in
      let w = JS.number(i < src.count ? src[i] : nil)
      return w.isFinite && w > 0 ? JS.round(w * 100) / 100 : 0
    }
    return out.contains { $0 > 0 } ? out : []
  }

  /// The weight planned for work set `i` of a pyramid, 0 when it has none.
  public static func pyramidWeightAt(_ cfg: JSON?, _ i: Int) -> Double {
    guard isPyramid(cfg), let pw = cfg["pyramidWeight"]?.array, !pw.isEmpty else { return 0 }
    return JS.max(0, JS.or0(pyramidTargetAt(pw, i)))
  }

  /// The rest a ticked work row of a pyramid earns (0: the exercise's own). `i` indexes `rows`, warm-ups included.
  public static func pyramidRestFor(_ target: JSON?, _ rows: [JSON]?, _ i: Int) -> Double {
    guard isPyramid(target), let pr = target["pyramidRest"]?.array, !pr.isEmpty else { return 0 }
    guard let rows, i >= 0, i < rows.count, JS.truthy(rows[i]), !WorkoutModel.isWarmupRow(rows[i]) else { return 0 }
    let k = rows.prefix(i).filter { !WorkoutModel.isWarmupRow($0) }.count
    return JS.max(0, JS.or0(pyramidTargetAt(pr, k)))
  }
}
