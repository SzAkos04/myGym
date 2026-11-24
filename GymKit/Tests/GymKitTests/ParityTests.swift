import Foundation
import Testing
@testable import GymKit

/// The web app's JavaScript is the oracle: scripts/parity/*.mjs ran each exported function on thousands of
/// generated inputs (messy ones included) and wrote down its answers; the Swift port must give the same answer
/// every time. Regenerate with `node scripts/parity/<module>.mjs` after the web's code changes.
struct ParityCase {
  let args: [JSON?]
  let out: JSON?
  let throwsInJS: Bool

  func arg(_ i: Int) -> JSON? { i < args.count ? args[i] : nil }
  func int(_ i: Int) -> Int { Int(JS.number(arg(i))) }
  func str(_ i: Int) -> String { arg(i)?.string ?? "" }
  func obj(_ i: Int) -> Obj { JS.objectOf(arg(i)) }
}

enum Parity {
  static func load(_ module: String) throws -> [String: [ParityCase]] {
    let url = try #require(Bundle.module.url(forResource: module, withExtension: "json", subdirectory: "Parity"))
    let table = try #require(try JSON(data: Data(contentsOf: url)).object)
    return table.mapValues { cases in
      (cases.array ?? []).map { c in
        let undef = Set((c["undef"]?.array ?? []).compactMap { $0.number.map(Int.init) })
        let args = (c["args"]?.array ?? []).enumerated().map { undef.contains($0.offset) ? nil : Optional($0.element) }
        return ParityCase(args: args, out: c["out"], throwsInJS: c["throws"] == .bool(true))
      }
    }
  }

  /// Runs every case through `ports[name]` and reports each mismatch (at most 5 per function, with its input).
  static func check(_ module: String, _ ports: [String: (ParityCase) -> JSON?]) throws {
    let table = try load(module)
    #expect(Set(table.keys) == Set(ports.keys), "functions without a port, or ports without goldens")
    for (name, cases) in table.sorted(by: { $0.key < $1.key }) {
      guard let port = ports[name] else { continue }
      var bad = 0
      for c in cases {
        let got = port(c)            // run even where the JS threw: the port must not crash on that input
        if c.throwsInJS || got == c.out { continue }
        bad += 1
        if bad <= 5 {
          Issue.record("\(module).\(name)\(c.args.map { $0.map { String(decoding: $0.data(), as: UTF8.self) } ?? "undefined" })\n  js:    \(c.out.map { String(decoding: $0.data(), as: UTF8.self) } ?? "undefined")\n  swift: \(got.map { String(decoding: $0.data(), as: UTF8.self) } ?? "undefined")")
        }
      }
      if bad > 5 { Issue.record("\(module).\(name): \(bad) of \(cases.count) cases differ") }
    }
  }
}

extension JSON {
  init(_ o: Obj) { self = .object(o) }
  init(_ d: Double) { self = .num(d) }
  init(_ s: String?) { self = s.map(JSON.string) ?? .null }
  init(_ b: Bool) { self = .bool(b) }
  init(_ a: [JSON]) { self = .array(a) }
  init(_ a: [Double]) { self = .array(a.map(JSON.num)) }
}

@Suite struct ParityTests {
  @Test func workoutModel() throws {
    typealias M = WorkoutModel
    try Parity.check("workout-model", [
      "phaseForSet": { JSON(M.phaseForSet($0.arg(0), fallback: $0.arg(1))) },
      "isWarmupRow": { JSON(M.isWarmupRow($0.arg(0))) },
      "setType": { JSON(M.setType($0.arg(0))) },
      "isFailureSet": { JSON(M.isFailureSet($0.arg(0))) },
      "toggleFailure": { JSON(M.toggleFailure($0.arg(0))) },
      "dropsOf": { JSON(M.dropsOf($0.arg(0))) },
      "clustersOf": { JSON(M.clustersOf($0.arg(0))) },
      "extraVolumeOf": { JSON(M.extraVolumeOf($0.arg(0))) },
      "addDrop": { JSON(M.addDrop($0.arg(0), $0.arg(1))) },
      "addCluster": { JSON(M.addCluster($0.arg(0), $0.arg(1))) },
      "removeDropAt": { JSON(M.removeDropAt($0.arg(0), $0.int(1))) },
      "removeClusterAt": { JSON(M.removeClusterAt($0.arg(0), $0.int(1))) },
      "setDropAt": { M.setDropAt($0.arg(0), $0.int(1), $0.obj(2)) },
      "setClusterAt": { M.setClusterAt($0.arg(0), $0.int(1), $0.obj(2)) },
      "nextDropWeight": { JSON(M.nextDropWeight($0.arg(0), $0.arg(1), grid: $0.arg(2))) },
      "nextBurstReps": { JSON(M.nextBurstReps($0.arg(0))) },
      "splitBurstReps": { JSON(M.splitBurstReps($0.arg(0))) },
      "isSideSet": { JSON(M.isSideSet($0.arg(0))) },
      "hasCompletedWork": { JSON(M.hasCompletedWork($0.arg(0))) },
      "completedVolumeOf": { JSON(M.completedVolumeOf($0.arg(0))) },
      "makeSideSet": { JSON(M.makeSideSet($0.arg(0))) },
      "syncSideAggregate": { JSON(M.syncSideAggregate($0.arg(0))) },
      "setSideField": { JSON(M.setSideField($0.arg(0), $0.str(1), $0.str(2), $0.arg(3))) },
      "sideFollows": { JSON(M.sideFollows($0.arg(0), $0.str(1), $0.str(2))) },
      "setSideFieldMirrored": { JSON(M.setSideFieldMirrored($0.arg(0), $0.str(1), $0.str(2), $0.arg(3))) },
      "toggleSide": { JSON(M.toggleSide($0.arg(0), $0.str(1))) },
      "addSideDrop": { JSON(M.addSideDrop($0.arg(0), $0.arg(1), grid: $0.arg(2))) },
      "removeSideDropAt": { JSON(M.removeSideDropAt($0.arg(0), $0.int(1))) },
      "setSideDropAt": { JSON(M.setSideDropAt($0.arg(0), $0.str(1), $0.int(2), $0.obj(3))) },
      "addSideCluster": { JSON(M.addSideCluster($0.arg(0), $0.arg(1))) },
      "removeSideClusterAt": { JSON(M.removeSideClusterAt($0.arg(0), $0.int(1))) },
      "setSideClusterAt": { JSON(M.setSideClusterAt($0.arg(0), $0.str(1), $0.int(2), $0.arg(3))) },
      "normalizeMode": { JSON(M.normalizeMode($0.arg(0), fallback: $0.arg(1))) },
      "modeForSet": { JSON(M.modeForSet($0.arg(0), $0.arg(1))) },
      "modeForEntry": { JSON(M.modeForEntry($0.arg(0), fallback: $0.arg(1))) },
    ])
  }
}
