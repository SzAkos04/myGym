import Foundation

/// A JSON value as it is, so a document can go through this app without anything it does not know about being
/// dropped or changed. Unlike JSONSerialization's NSNumber, `true` and `1` stay different things.
public enum JSON: Equatable, Sendable {
  case null
  case bool(Bool)
  case number(Double)
  case string(String)
  case array([JSON])
  case object([String: JSON])

  public subscript(key: String) -> JSON? {
    if case .object(let o) = self { return o[key] }
    return nil
  }

  public var string: String? { if case .string(let s) = self { return s }; return nil }
  public var number: Double? { if case .number(let n) = self { return n }; return nil }
  public var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
  public var array: [JSON]? { if case .array(let a) = self { return a }; return nil }
  public var object: [String: JSON]? { if case .object(let o) = self { return o }; return nil }

  /// Parsed by Foundation's own parser (several times faster than a Decodable here), telling `true` from `1` by
  /// the CFBoolean JSONSerialization uses for literals.
  public init(data: Data) throws { self = JSON(any: try JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) }

  private init(any v: Any) {
    switch v {
    case let n as NSNumber: self = CFGetTypeID(n) == CFBooleanGetTypeID() ? .bool(n.boolValue) : .number(n.doubleValue)
    case let s as String: self = .string(s)
    case let a as [Any]: self = .array(a.map(JSON.init(any:)))
    case let o as [String: Any]: self = .object(o.mapValues(JSON.init(any:)))
    default: self = .null
    }
  }

  /// Compact JSON, as the web's JSON.stringify writes it: integers without a fraction (millisecond
  /// timestamps exactly), other numbers in their shortest form, only what must be escaped escaped.
  public func data() -> Data {
    var out = ""
    write(into: &out)
    return Data(out.utf8)
  }

  private func write(into out: inout String) {
    switch self {
    case .null: out += "null"
    case .bool(let b): out += b ? "true" : "false"
    case .number(let n):
      // Exact below 2^53, where every integer a Double holds is the integer itself.
      if n == n.rounded(), abs(n) <= 9_007_199_254_740_992 { out += String(Int64(n)) } else { out += "\(n)" }
    case .string(let s): JSON.quote(s, into: &out)
    case .array(let a):
      out += "["
      for (i, v) in a.enumerated() { if i > 0 { out += "," }; v.write(into: &out) }
      out += "]"
    case .object(let o):
      out += "{"
      for (i, k) in o.keys.sorted().enumerated() {
        if i > 0 { out += "," }
        JSON.quote(k, into: &out); out += ":"; o[k]!.write(into: &out)
      }
      out += "}"
    }
  }

  private static func quote(_ s: String, into out: inout String) {
    out += "\""
    for u in s.unicodeScalars {
      switch u {
      case "\"": out += "\\\""
      case "\\": out += "\\\\"
      case "\n": out += "\\n"
      case "\r": out += "\\r"
      case "\t": out += "\\t"
      case _ where u.value < 0x20: out += String(format: "\\u%04x", u.value)
      default: out.unicodeScalars.append(u)
      }
    }
    out += "\""
  }
}
