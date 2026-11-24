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
    var table = try load(module)
    table["$setup"] = nil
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
  init(_ d: Double?) { self = d.map(JSON.num) ?? .null }
  init(_ a: [Double]?) { self = a.map { .array($0.map(JSON.num)) } ?? .null }
}

/// `undefined` where the JS returns nothing (an Optional the port returns as nil and the web as undefined).
func undef(_ v: JSON?) -> JSON? { v }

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

  @Test func leaves() throws {
    let setup = try Parity.load("leaves")["$setup"]?.first?.arg(0)
    Catalog.shared.registerCustom(setup?["custom"])
    defer { Catalog.shared.registerCustom(nil) }
    typealias X = Exercises
    typealias D = Dumbbells
    func dbl(_ v: JSON?) -> Double { JS.number(v) }
    func list(_ v: JSON?) -> [Double]? { v?.array.map { $0.map(JS.number) } }
    try Parity.check("leaves", [
      "isCardio": { JSON(X.isCardio($0.arg(0))) },
      "isBodyweightEq": { JSON(X.isBodyweightEq($0.arg(0))) },
      "isLoadedEq": { JSON(X.isLoadedEq($0.arg(0))) },
      "defaultIncrement": { JSON(X.defaultIncrement($0.arg(0), $0.arg(1))) },
      "isAssisted": { JSON(X.isAssisted($0.arg(0))) },
      "betterWeight": { JSON(X.betterWeight($0.arg(0), dbl($0.arg(1)), dbl($0.arg(2)))) },
      "beatsWeight": { JSON(X.beatsWeight($0.arg(0), dbl($0.arg(1)), dbl($0.arg(2)))) },
      "usesBar": { JSON(X.usesBar($0.arg(0))) },
      "defaultBarWeight": { JSON(X.defaultBarWeight($0.arg(0), $0.arg(1))) },
      "isNoBar": { JSON(X.isNoBar($0.arg(0), $0.arg(1))) },
      "hasBarOverride": { JSON(X.hasBarOverride($0.arg(0), $0.arg(1))) },
      "barWeightFor": { X.barWeightFor($0.arg(0), $0.arg(1)) ?? .null },
      "plateSplit": { JSON(X.plateSplit($0.arg(0), $0.arg(1))) },
      "normalizeRepRange": { JSON(RepRange.normalizeRepRange($0.arg(0), $0.arg(1), stride: $0.arg(2))) },
      "isPyramid": { JSON(Pyramid.isPyramid($0.arg(0))) },
      "normalizePyramid": { JSON(Pyramid.normalizePyramid($0.arg(0), stride: $0.arg(1).map(JS.number) ?? 1)) },
      "pyramidFromFlat": { JSON(Pyramid.pyramidFromFlat($0.arg(0))) },
      "flatFromPyramid": { JSON(Pyramid.flatFromPyramid($0.arg(0)?.array ?? [])) },
      "pyramidLabel": { JSON(Pyramid.pyramidLabel($0.arg(0)?.array ?? [])) },
      "pyramidTargetAt": { undef(Pyramid.pyramidTargetAt($0.arg(0)?.array ?? [], $0.int(1))) },
      "normalizePyramidRest": { JSON(Pyramid.normalizePyramidRest($0.arg(0), $0.int(1))) },
      "normalizePyramidWeight": { JSON(Pyramid.normalizePyramidWeight($0.arg(0), $0.int(1))) },
      "pyramidWeightAt": { JSON(Pyramid.pyramidWeightAt($0.arg(0), $0.int(1))) },
      "pyramidRestFor": { JSON(Pyramid.pyramidRestFor($0.arg(0), $0.arg(1)?.array, $0.int(2))) },
      "isBackoff": { JSON(Backoff.isBackoff($0.arg(0))) },
      "backoffAt": { JSON(Backoff.backoffAt($0.arg(0), dbl($0.arg(1)), $0.arg(2))) },
      "backoffStepOf": { Backoff.backoffStepOf($0.arg(0), $0.arg(1)) },
      "backoffWeights": { JSON(Backoff.backoffWeights($0.arg(0), $0.arg(1), $0.arg(2))) },
      "applyBackoff": { JSON(Backoff.applyBackoff($0.arg(0)?.array ?? [], $0.arg(1))) },
      "dbLoadOf": { JSON(D.dbLoadOf($0.arg(0))) },
      "dbLoadFor": { JSON(D.dbLoadFor($0.arg(0), $0.arg(1))) },
      "isOneArm": { JSON(D.isOneArm($0.arg(0))) },
      "bellsIn": { JSON(D.bellsIn($0.arg(0))) },
      "withMeaning": { JSON(D.withMeaning($0.arg(0), $0.arg(1), id: $0.arg(2))) },
      "entryDbLoad": { JSON(D.entryDbLoad($0.arg(0))) },
      "volumeFactor": { JSON(D.volumeFactor($0.arg(0))) },
      "meaningFactor": { JSON(D.meaningFactor($0.arg(0)?.string, $0.arg(1)?.string, $0.arg(2))) },
      "entryAs": { D.entryAs($0.arg(0), $0.arg(1)?.string) },
      "historyAs": { D.historyAs($0.arg(0), $0.arg(1), $0.arg(2)?.string) },
      "currentDbLoad": { JSON(D.currentDbLoad($0.arg(0), $0.arg(1))) },
      "cleanWeights": { JSON(D.cleanWeights($0.arg(0))) },
      "dumbbellsOf": { JSON(D.dumbbellsOf($0.arg(0))) },
      "ownedWeightsFor": { JSON(D.ownedWeightsFor($0.arg(0), $0.arg(1))) },
      "ownedUp": { JSON(D.ownedUp(list($0.arg(0)), $0.arg(1), $0.arg(2).map { Int(JS.number($0)) } ?? 1)) },
      "ownedDown": { JSON(D.ownedDown(list($0.arg(0)), $0.arg(1))) },
      "ownedFloor": { JSON(D.ownedFloor(list($0.arg(0)), dbl($0.arg(1)))) },
      "stepOwned": { JSON(D.stepOwned(list($0.arg(0)), $0.arg(1), dbl($0.arg(2)))) },
      "ownedDeload": { JSON(D.ownedDeload(list($0.arg(0)), dbl($0.arg(1)), dbl($0.arg(2)))) },
      "ownedAround": { JSON(D.ownedAround(dbl($0.arg(0)), list($0.arg(1)), dbl($0.arg(2)), $0.arg(3) == .bool(true))) },
    ])
  }

  @Test func history() throws {
    let setup = try Parity.load("history")["$setup"]?.first?.arg(0)
    Catalog.shared.registerCustom(setup?["custom"])
    History.analysis = true
    defer { Catalog.shared.registerCustom(nil); History.analysis = false }
    typealias H = History
    func rows(_ v: JSON?) -> [JSON] { v?.array ?? [] }
    func optObj(_ o: Obj?) -> JSON { o.map(JSON.object) ?? .null }
    func optRows(_ a: [JSON]?) -> JSON? { a.map(JSON.array) }
    func num(_ v: JSON?) -> Double? { v.flatMap { JS.isNullish($0) ? nil : JS.number($0) } }
    try Parity.check("history", [
      "workoutAt": { JSON(H.workoutAt($0.arg(0))) },
      "modeOf": { JSON(H.modeOf($0.arg(0))) },
      "isBw": { JSON(H.isBw($0.arg(0))) },
      "isPerSide": { JSON(H.isPerSide($0.arg(0))) },
      "sideReps": { JSON(H.sideReps($0.arg(0))) },
      "setsFromRows": { JSON(H.setsFromRows($0.arg(0), $0.arg(1))) },
      "fmtSec": { JSON(H.fmtSec($0.arg(0))) },
      "stepEffort": { JSON(H.stepEffort($0.str(0), num($0.arg(1)), JS.number($0.arg(2)))) },
      "capEffort": { c in let v = H.capEffort(c.str(0), num(c.arg(1))); return v.map(JSON.num) ?? (c.arg(1) == nil ? nil : .null) },
      "effortOf": { JSON(H.effortOf($0.arg(0))) },
      "defaultConfig": { JSON(H.defaultConfig($0.arg(0), $0.arg(1), $0.arg(2))) },
      "cleanupSg": { JSON(H.cleanupSg(rows($0.arg(0)))) },
      "pairAdjacent": { optRows(H.pairAdjacent(rows($0.arg(0)), $0.int(1), $0.int(2), $0.arg(3))) },
      "unpairSuperset": { optRows(H.unpairSuperset(rows($0.arg(0)), $0.int(1))) },
      "supersetUnits": { JSON(H.supersetUnits(rows($0.arg(0))).map { JSON($0.map(Double.init)) }) },
      "sessionSections": { JSON(H.sessionSections($0.arg(0)).map(JSON.object)) },
      "moveSupersetUnit": { optRows(H.moveSupersetUnit(rows($0.arg(0)), $0.int(1), $0.int(2))) ?? .null },
      "moveRoutineEntry": { optRows(H.moveRoutineEntry(rows($0.arg(0)), $0.int(1), $0.int(2))) ?? .null },
      "entryExcluded": { JSON(H.entryExcluded($0.arg(0), $0.arg(1))) },
      "entryRoutineId": { H.entryRoutineId($0.arg(0), $0.arg(1)) },
      "lastEntryFor": { optObj(H.lastEntryFor($0.arg(0), $0.arg(1), $0.arg(2))) },
      "lastEntryForRoutine": { optObj(H.lastEntryFor($0.arg(0), $0.arg(1), $0.arg(2))) },
      "buildSetsForRoutine": { JSON(H.buildSets($0.arg(0), $0.arg(1), $0.obj(2))) },
      "rerampRamped": { JSON(H.rerampWarmups(rows($0.arg(0)), step: $0.arg(1), floor: $0.arg(2))) },
      "insertWarmupRamped": { JSON(H.insertWarmupRow(rows($0.arg(0)), $0.str(1), $0.arg(2), step: $0.arg(3), floor: $0.arg(4))) },
      "pinnedNoteFor": { optObj(H.pinnedNoteFor($0.arg(0), $0.arg(1))) },
      "exNoteFor": { JSON(H.exNoteFor($0.arg(0), $0.arg(1))) },
      "freestyleConfig": { JSON(H.freestyleConfig($0.arg(0), $0.arg(1))) },
      "bestWeightFor": { JSON(H.bestWeightFor($0.arg(0), $0.arg(1), $0.arg(2)?.string)) },
      "buildSets": { JSON(H.buildSets($0.arg(0), $0.arg(1), $0.obj(2))) },
      "barFloor": { JSON(H.barFloor($0.arg(0), $0.arg(1))) },
      "applyIntensifierPlan": { JSON(H.applyIntensifierPlan(rows($0.arg(0)), $0.arg(1), grid: $0.arg(2))) },
      "applyFailurePlan": { JSON(H.applyFailurePlan(rows($0.arg(0)), $0.arg(1))) },
      "workoutVolume": { JSON(H.workoutVolume($0.arg(0))) },
      "workoutDay": { JSON(H.workoutDay($0.arg(0))) },
      "workoutDuration": { JSON(H.workoutDuration($0.arg(0))) },
      "setUnits": { JSON(H.setUnits($0.arg(0))) },
      "doneUnits": { JSON(H.doneUnits($0.arg(0))) },
      "setUnitsTotal": { JSON(H.setUnitsTotal($0.arg(0))) },
      "setsDone": { JSON(H.setsDone($0.arg(0))) },
      "workSetsDone": { JSON(H.workSetsDone($0.arg(0))) },
      "lastBW": { H.lastBW($0.arg(0)) ?? .null },
      "cascadeWeight": { JSON(H.cascadeWeight(rows($0.arg(0)), $0.int(1), $0.arg(2), side: $0.arg(3)?.string, backoffStep: $0.arg(4))) },
      "rerampWarmups": { JSON(H.rerampWarmups(rows($0.arg(0)), step: $0.arg(1), floor: $0.arg(2))) },
      "insertWarmupRow": { JSON(H.insertWarmupRow(rows($0.arg(0)), $0.str(1), $0.arg(2), step: $0.arg(3), floor: $0.arg(4))) },
      "canBeWarmup": { JSON(H.canBeWarmup($0.arg(0))) },
      "makeWarmupAt": { JSON(H.makeWarmupAt(rows($0.arg(0)), $0.int(1))) },
      "makeWorkAt": { JSON(H.makeWorkAt(rows($0.arg(0)), $0.int(1))) },
      "setSpanAt": { c in let (a, b) = H.setSpanAt(rows(c.arg(0)), c.int(1)); return JSON([Double(a), Double(b)]) },
      "copySpanAt": { c in let s = H.copySpanAt(rows(c.arg(0)), c.int(1)); return .object(["start": .num(Double(s.start)), "end": .num(Double(s.end))]) },
      "copyRowAt": { JSON(H.copyRowAt(rows($0.arg(0)), $0.int(1))) },
      "insertRowAt": { c in
        let i = c.arg(1).flatMap { v -> Int? in let n = JS.number(v); return n == n.rounded() && n.isFinite ? Int(n) : nil }
        return JSON(H.insertRowAt(rows(c.arg(0)), i, c.arg(2) ?? .null)) },
      "removeRowAt": { JSON(H.removeRowAt(rows($0.arg(0)), $0.int(1))) },
      "removeLastSet": { JSON(H.removeLastSet(rows($0.arg(0)))) },
      "metricRowsForEntry": { JSON(H.metricRowsForEntry($0.arg(0), $0.arg(1))) },
      "metricModeForEntry": { JSON(H.metricModeForEntry($0.arg(0), fallback: $0.arg(1))) },
      "entriesForExercise": { JSON(H.entriesForExercise($0.arg(0), $0.arg(1))) },
      "completedRepsOf": { JSON(H.completedRepsOf($0.arg(0))) },
      "bestWeightForEntry": { JSON(H.bestWeightForEntry($0.arg(0))) },
    ])
  }
}
