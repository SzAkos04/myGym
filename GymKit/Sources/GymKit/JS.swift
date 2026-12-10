import Foundation

/// JavaScript's value semantics, for porting the web app's training logic line by line. The rows the web
/// writes are loose (a weight may be a string an older build wrote, a key may be missing), and the web's
/// code decides what those mean with `Number(x) || 0`, truthiness and `== null`. The port asks the same
/// questions the same way, so a parity test can hold it to the JavaScript's exact answers.
///
/// `JSON?` stands for a JS value: `nil` is `undefined` (a missing key), `.null` is `null`.
public typealias Obj = [String: JSON]

public enum JS {
  /// `Number(v)`.
  public static func number(_ v: JSON?) -> Double {
    switch v {
    case nil: return .nan
    case .null?: return 0
    case .bool(let b)?: return b ? 1 : 0
    case .number(let n)?: return n
    case .string(let s)?: return number(string: s)
    case .array(let a)?: return a.isEmpty ? 0 : a.count == 1 ? number(a[0].isScalar ? a[0] : nil) : .nan
    case .object?: return .nan
    }
  }

  static func number(string s: String) -> Double {
    let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return 0 }
    switch t {
    case "Infinity", "+Infinity": return .infinity
    case "-Infinity": return -.infinity
    default: break
    }
    // Swift also reads "inf", "nan" and hex floats; JavaScript's Number does not (or not the same way).
    if t.lowercased().contains("n") || t.lowercased().contains("x") || t.contains("_") { return .nan }
    return Double(t) ?? .nan
  }

  /// `Number(v) || 0`: NaN and zero both become 0.
  public static func or0(_ v: JSON?) -> Double { let n = number(v); return n.isNaN || n == 0 ? 0 : n }

  /// `!!v`.
  public static func truthy(_ v: JSON?) -> Bool {
    switch v {
    case nil, .null?: return false
    case .bool(let b)?: return b
    case .number(let n)?: return n != 0 && !n.isNaN
    case .string(let s)?: return !s.isEmpty
    case .array?, .object?: return true
    }
  }

  /// `v == null` (null or undefined).
  public static func isNullish(_ v: JSON?) -> Bool { v == nil || v == .null }

  /// A document number as an Int kept within lo...hi (NaN is lo): Int(x) traps on NaN and past Int's range,
  /// and a document can hold any number.
  public static func int(_ x: Double, _ lo: Int, _ hi: Int) -> Int { x.isNaN ? lo : Int(Swift.min(Swift.max(x, Double(lo)), Double(hi))) }

  /// `Math.round`: halves go up, towards +∞.
  public static func round(_ x: Double) -> Double {
    if !x.isFinite { return x }
    let f = x.rounded(.down)
    return x - f >= 0.5 ? f + 1 : f
  }

  /// `Math.max(...xs)`: NaN if any is NaN, -∞ for none.
  public static func max(_ xs: Double...) -> Double { max(xs) }
  public static func max(_ xs: [Double]) -> Double {
    var m = -Double.infinity
    for x in xs { if x.isNaN { return .nan }; if x > m || (x == 0 && m == 0 && x.sign == .plus) { m = x } }
    return m
  }
  /// `Math.min(...xs)`: NaN if any is NaN, +∞ for none.
  public static func min(_ xs: Double...) -> Double { min(xs) }
  public static func min(_ xs: [Double]) -> Double {
    var m = Double.infinity
    for x in xs { if x.isNaN { return .nan }; if x < m || (x == 0 && m == 0 && x.sign == .minus) { m = x } }
    return m
  }

  /// `objectOf` in the web's code: the value when it is a plain object, otherwise `{}`.
  public static func objectOf(_ v: JSON?) -> Obj { v?.object ?? [:] }

  /// `Array.isArray(v) ? v : []`.
  public static func arrayOf(_ v: JSON?) -> [JSON] { v?.array ?? [] }

  /// `typeof v === 'string' ? v.trim().toLowerCase() : ''`.
  public static func token(_ v: JSON?) -> String {
    v?.string?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
  }

  /// `String(v)` for the values the web passes to it.
  public static func string(_ v: JSON?) -> String {
    switch v {
    case nil: return "undefined"
    case .null?: return "null"
    case .bool(let b)?: return b ? "true" : "false"
    case .number(let n)?: return n.isNaN ? "NaN" : n == n.rounded() && abs(n) < 9e18 ? String(Int64(n)) : "\(n)"
    case .string(let s)?: return s
    case .array(let a)?: return a.map { $0 == .null ? "" : string($0) }.joined(separator: ",")
    case .object?: return "[object Object]"
    }
  }

  /// `a - b` / `a + b` when either may be a string the web wrote: JavaScript turns both into numbers for `-`.
  public static func minus(_ a: JSON?, _ b: JSON?) -> Double { number(a) - number(b) }
}

extension JSON {
  /// A number as JSON.stringify writes it: NaN and ±∞ become null.
  public static func num(_ d: Double) -> JSON { d.isFinite ? .number(d) : .null }
  var isScalar: Bool { switch self { case .array, .object: false; default: true } }
}

extension Optional where Wrapped == JSON {
  /// `v?.key` on any JS value: a non-object has no keys.
  public subscript(key: String) -> JSON? { self?[key] }
  /// `v?.[i]`.
  public subscript(index: Int) -> JSON? {
    guard case .array(let a)? = self, index >= 0, index < a.count else { return nil }
    return a[index]
  }
}
