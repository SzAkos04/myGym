import Foundation
import Testing
@testable import GymKit

/// The state document belongs to the web app as much as to this one: whatever this app does not understand
/// must come back out exactly as it went in, or the web loses it (docs/PLAN.md §3.1).
@Suite struct DocumentTests {
  static func fixture(_ name: String) throws -> Data {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try Data(contentsOf: url)
  }

  /// Equal as JSON: the same values, key order free. Foundation's own parser is the judge, not ours.
  static func sameJSON(_ a: Data, _ b: Data) throws -> Bool {
    let x = try JSONSerialization.jsonObject(with: a, options: .fragmentsAllowed)
    let y = try JSONSerialization.jsonObject(with: b, options: .fragmentsAllowed)
    return (x as AnyObject).isEqual(y)
  }

  @Test(arguments: ["demo-state", "native-contract", "edge-cases"])
  func readAndWrittenBackIsTheSameJSON(_ name: String) throws {
    let data = try Self.fixture(name)
    let doc = try GymDocument(data: data)
    #expect(try Self.sameJSON(doc.data(), data))
    #expect(try GymDocument(data: doc.data()) == doc)   // and once more, from our own output
  }

  @Test func booleansStayBooleansAndNumbersStayNumbers() throws {
    let doc = try GymDocument(data: Self.fixture("edge-cases"))
    #expect(doc.raw["sound"] == .bool(true))
    #expect(doc.raw["keepAwake"] == .bool(false))
    #expect(doc.raw["zero"] == .number(0))
    #expect(doc.raw["nested"]?["flags"] == .array([.bool(false), .number(0), .number(1), .bool(true)]))
    let out = String(decoding: try doc.data(), as: UTF8.self)
    #expect(out.contains("\"flags\":[false,0,1,true]"))
  }

  @Test func millisecondTimestampsAndIntegersAreWrittenExactly() throws {
    let doc = try GymDocument(data: Self.fixture("edge-cases"))
    let out = String(decoding: try doc.data(), as: UTF8.self)
    #expect(out.contains("\"_ts\":1763652000123"))
    #expect(out.contains("\"start\":1763650800000"))
    #expect(out.contains("\"bigInt\":9007199254740991"))
    #expect(out.contains("\"ratio\":0.1"))
    #expect(out.contains("\"w\":80.4"))
    #expect(out.contains("\"restSec\":120,") || out.contains("\"restSec\":120}"))
  }

  @Test func typedReadsWithTheWebsDefaults() throws {
    let edge = try GymDocument(data: Self.fixture("edge-cases"))
    #expect(edge.unit == "lb")
    #expect(edge.restSec == 120)
    #expect(edge.workouts.count == 1)
    #expect(edge.exWeights["0025"] == 60)
    // A profile that never set them reads as the web's DEF (frontend/src/store/useStore.js).
    let empty = try GymDocument(data: Data("{}".utf8))
    #expect(empty.unit == "kg")
    #expect(empty.restSec == 90)
    #expect(empty.workouts.isEmpty && empty.routines.isEmpty && empty.exWeights.isEmpty)
  }

  @Test func aDocumentThatIsNotAnObjectIsRefused() {
    #expect(throws: (any Error).self) { try GymDocument(data: Data("[]".utf8)) }
    #expect(throws: (any Error).self) { try GymDocument(data: Data("{\"a\":".utf8)) }
  }
}
