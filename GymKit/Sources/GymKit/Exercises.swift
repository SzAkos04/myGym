import Foundation

/// The exercise index (lib/exercises.js `EXIDX`): the built-in catalogue (Resources/catalogue.json, written by
/// scripts/gen-catalogue.mjs) plus the profile's own exercises (`registerCustom`, from `S.customEx`), which
/// shadow a built-in of the same id. An alias (a drawing's id) resolves to the exercise it draws.
public final class Catalog: @unchecked Sendable {
  public static let shared = Catalog()

  private let lock = NSLock()
  private var builtin: [String: Obj] = [:]
  private var alias: [String: String] = [:]
  private var custom: [String: Obj] = [:]
  public private(set) var exercises: [Obj] = []

  init() {
    let bundles: [Bundle] = {
      #if SWIFT_PACKAGE
      return [Bundle.module]
      #else
      return [Bundle.main]
      #endif
    }()
    for b in bundles {
      if let url = b.url(forResource: "catalogue", withExtension: "json") ?? b.url(forResource: "catalogue", withExtension: "json", subdirectory: "Resources"),
         let data = try? Data(contentsOf: url), let root = try? JSON(data: data) {
        load(root)
        return
      }
    }
  }

  func load(_ root: JSON) {
    exercises = (root["exercises"]?.array ?? []).compactMap(\.object)
    for e in exercises { if let id = e["id"]?.string { builtin[id] = e } }
    alias = (root["alias"]?.object ?? [:]).compactMapValues(\.string)
  }

  /// `EXIDX[id]`.
  public subscript(id: String) -> Obj? {
    lock.lock(); defer { lock.unlock() }
    if let c = custom[id] { return c }
    if let b = builtin[id] { return b }
    if let to = alias[id], let b = builtin[to] { return b }
    return nil
  }

  /// `registerCustom(list)`: the profile's own exercises, replacing the previous profile's.
  public func registerCustom(_ list: JSON?) {
    var next: [String: Obj] = [:]
    for e in list?.array ?? [] {
      guard let o = e.object, let id = o["id"], !JS.isNullish(id) else { continue }
      next[JS.string(id)] = o
    }
    lock.lock(); custom = next; lock.unlock()
  }
}

/// Port of the parts of lib/exercises.js and lib/bar.js the training logic reads.
public enum Exercises {
  /// `typeof exOrId === 'string' ? EXIDX[exOrId] : exOrId`.
  public static func exOf(_ exOrId: JSON?) -> JSON? {
    if case .string(let id)? = exOrId { return Catalog.shared[id].map(JSON.object) }
    return exOrId
  }
  static func eqOf(_ idOrEx: JSON?) -> JSON? { exOf(idOrEx)["eq"] }

  public static func isCardio(_ idOrEx: JSON?) -> Bool { exOf(idOrEx)["bp"] == .string("cardio") }

  static let bodyweightEq: Set<String> = ["body weight", "band", "resistance band"]
  public static func isBodyweightEq(_ idOrEx: JSON?) -> Bool { eqOf(idOrEx)?.string.map(bodyweightEq.contains) ?? false }

  static let loadedEq: Set<String> = ["barbell", "ez barbell", "olympic barbell", "trap bar", "dumbbell", "kettlebell", "clubbell", "macebell", "cable", "leverage machine", "smith machine", "sled machine", "weighted"]
  public static func isLoadedEq(_ idOrEx: JSON?) -> Bool { eqOf(idOrEx)?.string.map(loadedEq.contains) ?? false }

  static let heavyBp = ["upper legs", "lower legs", "back", "hips", "glutes"]
  /// Default load step: lower-body lifts take the bigger jump.
  public static func defaultIncrement(_ exId: JSON?, _ unit: JSON?) -> Double {
    let ex = exId.map { Catalog.shared[JS.string($0)] } ?? nil
    let heavy = ex.map { e in e["bp"]?.string.map(heavyBp.contains) ?? false } ?? false
    if unit == .string("lb") { return heavy ? 10 : 5 }
    return heavy ? 5 : 2.5
  }

  static let assistedName = try! NSRegularExpression(pattern: "\\bassist(ed)?\\b", options: .caseInsensitive)
  static func matches(_ re: NSRegularExpression, _ s: String) -> Bool {
    re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
  }
  static func assistedShape(_ ex: JSON?) -> Bool {
    if case .bool(let b)? = ex["assisted"] { return b }
    guard ex["eq"] == .string("leverage machine") else { return false }
    let n = JS.truthy(ex["n"]) ? JS.string(ex["n"]) : ""
    return matches(assistedName, n)
  }

  /// Assistance machines run the other way round: a smaller number is the harder set.
  public static func isAssisted(_ idOrEx: JSON?) -> Bool {
    guard JS.truthy(idOrEx) else { return false }
    if case .string(let id)? = idOrEx { return assistedShape(Catalog.shared[id].map(JSON.object)) }
    if case .bool(let b)? = idOrEx["assisted"] { return b }
    if case .bool(let b)? = idOrEx["target"]["assisted"] { return b }
    let known: JSON? = JS.truthy(idOrEx["id"]) ? Catalog.shared[JS.string(idOrEx["id"])].map(JSON.object) : nil
    return assistedShape(JS.truthy(known) ? known : idOrEx)
  }

  /// The better of two loads: less assistance, or more weight.
  public static func betterWeight(_ idOrEx: JSON?, _ a: Double, _ b: Double) -> Double {
    isAssisted(idOrEx) ? JS.min(a, b) : JS.max(a, b)
  }
  /// Is `w` a better load than `prev`? `prev` of 0 means nothing logged yet.
  public static func beatsWeight(_ idOrEx: JSON?, _ w: Double, _ prev: Double) -> Bool {
    w > 0 && (prev <= 0 || (isAssisted(idOrEx) ? w < prev : w > prev))
  }

  // MARK: bar.js

  public static let barEq: Set<String> = ["barbell", "olympic barbell", "ez barbell", "smith machine", "trap bar"]
  static let defaultBarKg: [String: Double] = ["barbell": 20, "olympic barbell": 20, "ez barbell": 10, "smith machine": 9, "trap bar": 25]
  static let defaultBarLb: [String: Double] = ["barbell": 45, "olympic barbell": 45, "ez barbell": 25, "smith machine": 20, "trap bar": 55]

  public static func usesBar(_ exOrId: JSON?) -> Bool { eqOf(exOrId)?.string.map(barEq.contains) ?? false }

  public static func defaultBarWeight(_ eq: JSON?, _ unit: JSON?) -> Double? {
    guard let e = eq?.string else { return nil }
    return (unit == .string("lb") ? defaultBarLb : defaultBarKg)[e]
  }

  static func ownBar(_ S: JSON?, _ exId: JSON?) -> JSON? {
    let map = JS.truthy(S["barWeights"]) ? S["barWeights"] : .object([:])
    return map[JS.string(exId)]
  }
  /// A stored 0 is "no bar", not "unset".
  public static func isNoBar(_ S: JSON?, _ exId: JSON?) -> Bool { ownBar(S, exId) == .number(0) }
  public static func hasBarOverride(_ S: JSON?, _ exId: JSON?) -> Bool {
    let own = ownBar(S, exId)
    return own == .number(0) || JS.gt(own, 0)
  }

  /// The bar weight for one exercise in the profile's unit; nil for anything that is not a bar exercise.
  public static func barWeightFor(_ S: JSON?, _ exOrId: JSON?) -> JSON? {
    let ex = exOf(exOrId)
    guard let eq = ex["eq"]?.string, barEq.contains(eq) else { return nil }
    let own = ownBar(S, ex["id"])
    if own == .number(0) { return .number(0) }
    if JS.gt(own, 0) { return own }
    return defaultBarWeight(.string(eq), S["unit"]).map(JSON.number)
  }

  /// Plates per side, (total − bar) / 2; nil when there is nothing sensible to show.
  public static func plateSplit(_ total: JSON?, _ bar: JSON?) -> Double? {
    if !JS.gt(total, 0) || !JS.ge(bar, 0) || JS.isNullish(bar) || JS.le(total, bar) { return nil }
    return JS.round(((JS.number(total) - JS.number(bar)) / 2) * 100) / 100
  }
}

extension JS {
  /// `a > b` and friends between values that JavaScript turns into numbers (never two strings here).
  public static func gt(_ a: JSON?, _ b: Double) -> Bool { number(a) > b }
  public static func ge(_ a: JSON?, _ b: Double) -> Bool { number(a) >= b }
  public static func le(_ a: JSON?, _ b: JSON?) -> Bool { number(a) <= number(b) }
}
