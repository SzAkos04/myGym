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
  /// `diverged`: functions the app deliberately no longer matches the web on (their goldens are not run).
  static func check(_ module: String, _ ports: [String: (ParityCase) -> JSON?], diverged: Set<String> = []) throws {
    var table = try load(module)
    table["$setup"] = nil
    for name in diverged { table[name] = nil }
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

/// The goldens' time zone (scripts/parity/lib.mjs ORACLE_TZ), for each parity test's own task: a run in another zone
/// (TZ=America/Los_Angeles swift test) reads the same calendar days the JavaScript did.
struct OracleTimeZone: SuiteTrait, TestTrait, TestScoping {
  static let zone = TimeZone(identifier: "Europe/Budapest")!
  var isRecursive: Bool { true }
  func provideScope(for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void) async throws {
    try await Dates.$zone.withValue(Self.zone) { try await function() }
  }
}
extension Trait where Self == OracleTimeZone { static var oracleTimeZone: Self { OracleTimeZone() } }

@Suite(.serialized, .oracleTimeZone) struct ParityTests {   // serialized: the catalogue and History.analysis are shared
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
      "buildSets": { c in
        let got = H.buildSets(c.arg(0), c.arg(1), c.obj(2))
        // The one deliberate difference (review round 3): a timed per-side count that is not whole (2.5) runs the
        // web's loop an odd number of times, so its last left row has no right; the app completes that pair. The case
        // still has to match the web's rows exactly, plus that one right row.
        if let js = c.out?.array, let last = js.last, last["side"] == .string("L"), History.modeOf(c.arg(1)) == "time" {
          var r = JS.objectOf(last); r["side"] = .string("R")
          return got == js + [.object(r)] ? c.out : JSON(got)
        }
        return JSON(got)
      },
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

  @Test func progression() throws {
    typealias P = Progression
    func optObj(_ o: Obj?) -> JSON { o.map(JSON.object) ?? .null }
    func rows(_ v: JSON?) -> [JSON] { v?.array ?? [] }
    try Parity.check("progression", [
      "nextPrescription": { JSON(P.nextPrescription($0.arg(0), $0.arg(1), $0.arg(2))) },
      "buildAndApply": { c in
        let S = c.arg(0), cfg = c.arg(1), routine = c.arg(2)
        var o: Obj = ["planReps": .bool(true)]
        o["rid"] = routine["id"]; o["step"] = c.arg(3)
        let built = History.buildSets(S, cfg, o)
        return JSON(P.applyPrescription(built, P.nextPrescription(S, cfg, routine), step: c.arg(3), floor: c.arg(4)))
      },
      "readSession": { JSON(P.readSession($0.arg(0), $0.arg(1))) },
      "sessionsFor": { JSON(P.sessionsFor($0.arg(0), $0.arg(1), $0.arg(2), $0.arg(3)).map(JSON.object)) },
      "stallCount": { c in JSON(P.stallCount(P.sessionsFor(c.arg(0), c.arg(1)["id"], c.arg(1)), c.str(2))) },
      "selectDeloadCandidate": { c in
        let a = c.arg(0)
        return optObj(P.selectDeloadCandidate(currentWeight: a["currentWeight"], targetWeight: a["targetWeight"], targetReps: a["targetReps"],
          step: JS.number(a["step"]), factor: a["factor"], reps: a["reps"], repsMin: a["repsMin"], perSide: a["perSide"] == .bool(true),
          owned: a["owned"]?.array?.map(JS.number)))
      },
      "plannedOf": { JSON(P.plannedOf($0.arg(0))) },
      "planChanged": { JSON(P.planChanged($0.arg(0), $0.arg(1))) },
      "policyFor": { JSON(P.policyFor($0.arg(0), $0.arg(1), $0.arg(2)?.string)) },
      "weightIncrement": { JSON(P.weightIncrement($0.arg(0), $0.arg(1))) },
      "epley1RM": { JSON(P.epley1RM($0.arg(0), $0.arg(1))) },
      "deloadTarget1RM": { JSON(P.deloadTarget1RM($0.arg(0), $0.arg(1), $0.arg(2), perSide: $0.arg(3) == .bool(true))) },
      "snapWeight": { JSON(P.snapWeight(JS.number($0.arg(0)), JS.number($0.arg(1)))) },
      "addStep": { JSON(P.addStep($0.arg(0), JS.number($0.arg(1)), JS.number($0.arg(2)))) },
      "stepWeight": { JSON(P.stepWeight($0.arg(0), JS.number($0.arg(1)), JS.number($0.arg(2)))) },
      "deloadTo": { c in JSON(c.arg(2).map { P.deloadTo(JS.number(c.arg(0)), JS.number(c.arg(1)), JS.number($0)) } ?? P.deloadTo(JS.number(c.arg(0)), JS.number(c.arg(1)))) },
      "tripleSetsOf": { c in let t = P.tripleSetsOf(c.arg(0)); return .object(["setsMin": .num(t.setsMin), "setsMax": .num(t.setsMax)]) },
      "simulate30": { c in
        // Replays the lifter of scripts/parity/progression.mjs simulate(): returns the steps as the Swift sees them,
        // and the harness compares that with nothing — the comparison is inside, step by step, so a drift is named.
        let sim = c.arg(0)
        var S = JS.objectOf(sim["S0"])
        let cfg = sim["cfg"], routine: JSON? = sim["routine"] == .null ? nil : sim["routine"]
        var workouts: [JSON] = []
        for (i, step) in JS.arrayOf(sim["steps"]).enumerated() {
          S["workouts"] = .array(workouts)
          let p = P.nextPrescription(.object(S), cfg, routine)
          if JSON.object(p) != step["p"] { Issue.record("simulate30 session \(i): prescription differs\n js:    \(String(decoding: (step["p"] ?? .null).data(), as: UTF8.self))\n swift: \(String(decoding: JSON.object(p).data(), as: UTF8.self))"); return .null }
          var o: Obj = ["planReps": .bool(true)]; o["rid"] = routine["id"]
          let built = P.applyPrescription(History.buildSets(.object(S), cfg, o), p)
          if JSON.array(built) != step["rows"] { Issue.record("simulate30 session \(i): rows differ\n js:    \(String(decoding: (step["rows"] ?? .null).data(), as: UTF8.self))\n swift: \(String(decoding: JSON.array(built).data(), as: UTF8.self))"); return .null }
          let cap = JS.number(step["capacity"])
          let logged: [JSON] = built.map { row in
            var o = JS.objectOf(row); o["done"] = .bool(true)
            let reps = { (v: JSON?) -> JSON in .num(cap != 0 ? JS.number(v) * cap : JS.max(0, JS.number(v) - 1)) }
            if JS.truthy(row["sides"]) {
              var L = JS.objectOf(row["sides"]["L"]); L["done"] = .bool(true); L["r"] = reps(L["r"])
              var R = JS.objectOf(row["sides"]["R"]); R["done"] = .bool(true); R["r"] = reps(R["r"])
              o["sides"] = .object(["L": .object(L), "R": .object(R)])
            } else if !JS.isNullish(row["sec"]) {
              o["sec"] = .num(cap != 0 ? JS.number(row["sec"]) : JS.max(0, JS.number(row["sec"]) - 5))
            } else {
              let r0 = JS.truthy(row["r"]) ? JS.number(row["r"]) : 0
              o["r"] = .num(cap != 0 ? r0 * cap : JS.max(0, r0 - 1))
            }
            return .object(o)
          }
          var entry: Obj = ["id": cfg["id"] ?? .null, "sets": .array(logged), "target": .object(JS.objectOf(cfg)), "planned": .object(P.plannedOf(cfg))]
          if let routine { entry["rid"] = routine["id"] }
          let day = String(format: "2026-03-%02d", 1 + i)
          workouts.append(.object(["id": .string("s\(i)"), "d": .string(day), "start": .num(1770000000000 + Double(i) * 86400000),
            "routineIds": .array(routine.map { [$0["id"] ?? .null] } ?? []), "entries": .array([.object(entry)])]))
        }
        return nil
      },
    ])
  }

  @Test func session() throws {
    typealias SS = Session
    func optObj(_ o: Obj?) -> JSON { o.map(JSON.object) ?? .null }
    func units(_ entries: [JSON]) -> [[Int]] {
      var u: [[Int]] = []
      for (i, e) in entries.enumerated() {
        if i > 0, JS.truthy(e["sg"]), entries[i - 1]["sg"] == e["sg"] { u[u.count - 1].append(i) } else { u.append([i]) }
      }
      return u
    }
    func entries(_ a: JSON?) -> [JSON] { JS.arrayOf(a["entries"]) }
    func pairs(_ v: JSON?) -> [Plates.Pair]? { v?.array?.map { Plates.Pair(w: JS.number($0["w"]), n: JS.number($0["n"])) } }
    func unitAt(_ a: JSON?, _ k: Int) -> [Int] { let u = units(entries(a)); return u.isEmpty ? [] : u[k % u.count] }
    try Parity.check("session", [
      "plannedConfigOf": { JSON(SS.plannedConfigOf($0.arg(0))) },
      "deriveSessionName": { c in JSON(SS.deriveSessionName((c.arg(0)?.array ?? []).compactMap(\.string))) },
      "nextUnfinishedUnit": { c in SS.nextUnfinishedUnit(entries(c.arg(0)), units(entries(c.arg(0))), c.int(1)).map { JSON($0.map(Double.init)) } ?? .null },
      "insertionIndexAfterCurrentUnit": { c in JSON(Double(SS.insertionIndexAfterCurrentUnit(units(entries(c.arg(0))), c.int(1), entries(c.arg(0)).count))) },
      "restSecFor": { c in
        let sr = c.arg(3).map { (idx: Int(JS.number($0["idx"])), sec: JS.number($0["sec"])) }
        let u = unitAt(c.arg(0), c.int(1))
        return JSON(SS.restSecFor(entries(c.arg(0)), u, JS.number(c.arg(2)), setRest: sr))
      },
      "warmupRestSecFor": { c in
        let es = entries(c.arg(0))
        return JSON(SS.warmupRestSecFor(es.isEmpty ? nil : es[c.int(1) % es.count], c.int(2), JS.number(c.arg(3))))
      },
      "supersetFlowStep": { c in
        guard let st = SS.supersetFlowStep(entries(c.arg(0)), unitAt(c.arg(0), c.int(1)), c.int(2)) else { return .null }
        return .object(["unitDone": .bool(st.unitDone), "roundDone": .bool(st.roundDone), "nextIdx": st.nextIdx.map { .num(Double($0)) } ?? .null])
      },
      "inventoryFor": { c in .array(Plates.inventoryFor(c.arg(0)).map { .object(["w": .num($0.w), "n": .num($0.n)]) }) },
      "plateStack": { c in let s = Plates.plateStack(c.arg(0), pairs(c.arg(1))); return .object(["plates": JSON(s.plates), "missing": .num(s.missing)]) },
      "plateDelta": { c in let d = Plates.plateDelta((c.arg(0)?.array ?? []).map(JS.number), (c.arg(1)?.array ?? []).map(JS.number)); return .object(["strip": JSON(d.strip), "add": JSON(d.add)]) },
      "loadKindFor": { JSON(Plates.loadKindFor($0.arg(0), $0.arg(1))) },
      "baseWeightFor": { JSON(Plates.baseWeightFor($0.arg(0), $0.arg(1))) },
      "rowLoad": { c in
        guard let l = Plates.rowLoad(c.str(0), c.arg(1), c.arg(2), pairs(c.arg(3))) else { return .null }
        var o: Obj = ["kind": .string(l.kind), "barOnly": .bool(l.barOnly), "perSide": .num(l.perSide), "plates": JSON(l.plates), "missing": .num(l.missing)]
        o["stack"] = l.stack.map(JSON.num)
        return .object(o)
      },
      "dropGridAt": { c in
        switch Plates.dropGrid(c.arg(0), c.arg(1)) {
        case .fn(let f): return JSON((c.arg(2)?.array ?? []).map { f(JS.number($0)) })
        case .step(let s): return .object(["step": .num(s)])
        }
      },
      "sessionEnd": { c in JSON(c.arg(2).map { SS.sessionEnd(c.arg(0), now: JS.number(c.arg(1)), gap: JS.number($0)) } ?? SS.sessionEnd(c.arg(0), now: JS.number(c.arg(1)))) },
      "sessionEndGaps": { c in JSON(SS.sessionEnd(c.arg(0), now: JS.number(c.arg(1)))) },
      "buildCompletedWorkout": { c in JSON(SS.buildCompletedWorkout(c.arg(0), end: JS.number(c.arg(1)), prs: c.arg(2)?.array ?? [])) },
      "estimate1RM": { c in JSON(SS.estimate1RM(c.arg(0), c.arg(1), c.arg(2)?.string ?? "epley", rir: c.arg(3))) },
      "bestSetOf": { c in
        let es = entries(c.arg(0))
        return optObj(SS.bestSetOf(es.isEmpty ? nil : es[c.int(1) % es.count], c.arg(2)?.string ?? "epley"))
      },
      "best1RM": { c in
        let ex = JS.arrayOf(JS.arrayOf(c.arg(0)["routines"]).first?["ex"])
        return optObj(SS.best1RM(c.arg(0), ex.isEmpty ? nil : ex[c.int(1) % ex.count]["id"]))
      },
      "is1RMRecord": { c in
        let es = entries(c.arg(1))
        guard !es.isEmpty else { return .null }
        let e = es[c.int(2) % es.count]
        return optObj(SS.is1RMRecord(c.arg(0), e["id"], e))
      },
    // Targets are manual since audit 021: a planned entry is the routine as written (or last time's sets), not the
    // web's progression, so these goldens no longer apply. ManualTargetsTests covers them instead.
    ], diverged: ["buildPlannedEntry", "buildCombinedEntries"])
  }

  @Test func live() throws {
    func A(_ c: ParityCase) -> Obj { JS.objectOf(c.arg(0)["active"]) }
    func tickedAll(_ S: JSON?, now: Double) -> Obj {
      var a = JS.objectOf(S["active"])
      for (idx, e) in JS.arrayOf(a["entries"]).enumerated() {
        for (i, s) in JS.arrayOf(e["sets"]).enumerated() where !JS.truthy(s["done"]) {
          a = Live.toggle(a, idx, i, now: now - 60000 * Double(i + 1)).active
        }
      }
      var o = JS.objectOf(S); o["active"] = .object(a); return o
    }
    /// The web's save drops an exercise with nothing done; iOS's "Finish as logged" keeps it (docs/audits 015), and with
    /// it the superset tags and hold times that follow. That one workout is compared as the web builds it from the
    /// same session (buildCompletedWorkout without keepOpen); the rest of the result as it is.
    func finished(_ f: Live.Finished?, _ S: Obj, now: Double) -> JSON {
      guard let f else { return .null }
      let A = S["active"]
      var web = Session.buildCompletedWorkout(A, end: Session.sessionEnd(A, now: now), prs: f.prs)
      web["vol"] = .num(History.workoutVolume(.object(web)))
      var state = f.state
      state["workouts"] = .array(JS.arrayOf(state["workouts"]).map { $0 == .object(f.workout) ? .object(web) : $0 })
      return .object(["state": .object(state), "workout": .object(web), "prs": .array(f.prs), "e1prs": .array(f.e1prs.map(JSON.object))])
    }
    try Parity.check("live", [
      "setField": { c in JSON(Live.setField(A(c), c.int(1), c.int(2), c.str(3), c.arg(4))) },
      "addSet": { c in JSON(Live.addSet(A(c), c.int(1))) },
      "removeSetAt": { c in Live.removeSetAt(A(c), c.int(1), c.int(2)).map(JSON.object) ?? .null },
      "addWarmup": { c in JSON(Live.addWarmup(c.arg(0)!, A(c), c.int(1))) },
      "toggle": { c in
        let t = Live.toggle(A(c), c.int(1), c.int(2), side: c.arg(3)?.string, now: JS.number(c.arg(4)))
        return .object(["active": .object(t.active), "checked": .bool(t.checked), "exerciseDone": .bool(t.exerciseDone), "workoutDone": .bool(t.workoutDone)])
      },
      "finishAll": { c in let S = tickedAll(c.arg(0), now: JS.number(c.arg(1))); return finished(Live.finish(S, now: JS.number(c.arg(1))), S, now: JS.number(c.arg(1))) },
      "finishAsIs": { c in let S = JS.objectOf(c.arg(0)); return finished(Live.finish(S, now: JS.number(c.arg(1))), S, now: JS.number(c.arg(1))) },
      "markAllSetsDone": { c in Live.markAllSetsDone(A(c))["entries"] ?? .null },
    ])
  }

  @Test func labels() throws {
    try Parity.check("labels", [
      "setLabel": { c in JSON(Labels.setLabel(c.arg(0), c.arg(1), c.arg(2), speedUnit: c.arg(3)?.string)) },
      "fmtNum": { c in JSON(Labels.num(c.arg(0))) },
      "fmtSpeed": { c in JSON(Labels.fmtSpeed(c.arg(0), c.arg(1)?.string)) },
    ])
  }

  @Test func units() throws {
    try Parity.check("units", [
      "convertWeight": { undef(Units.weight($0.arg(0), $0.arg(1) ?? .null, $0.arg(2) ?? .null)) },
      "convertBodyWeight": { undef(Units.bodyWeight($0.arg(0), $0.arg(1) ?? .null, $0.arg(2) ?? .null)) },
      "convertStateUnit": { .object(Units.convertState($0.obj(0), to: $0.arg(1) ?? .null)) },
    ])
  }

  @Test func rotation() throws {
    typealias R = Rotation
    func S(_ c: ParityCase) -> Obj { c.obj(0) }
    func mut(_ out: (Obj, Bool)) -> JSON { .object(["s": .object(out.0), "ret": .bool(out.1)]) }
    func mut(_ out: Obj) -> JSON { .object(["s": .object(out), "ret": .null]) }
    func view(_ v: R.View?) -> JSON {
      guard let v else { return .null }
      return .object(["label": .string(v.label), "remaining": .array(v.remaining), "complete": .bool(v.complete), "startsOn": .string(v.startsOn), "waiting": .bool(v.waiting),
                      "items": .array(v.items.map { i in var o: Obj = ["id": i.id, "name": .string(i.name), "state": .string(i.state)]; o["on"] = i.on.map(JSON.string); return .object(o) })])
    }
    let n = { (c: ParityCase, i: Int) in JS.number(c.arg(i)) }
    try Parity.check("rotation", [
      "queueOf": { c in R.queueOf(c.arg(0)).map(JSON.object) ?? .null },
      "queueDone": { c in .array(R.queueDone(c.arg(0))) },
      "queueRemaining": { c in .array(R.queueRemaining(c.arg(0))) },
      "queueNext": { c in R.queueNext(c.arg(0), c.str(1), c.str(2)) ?? .null },
      "queueLiveOn": { c in .bool(R.queueLiveOn(c.arg(0), c.str(1), c.str(2))) },
      "pinState": { c in R.pinState(c.arg(0), c.arg(1)).map(JSON.string) ?? .null },
      "queueView": { c in view(R.queueView(c.arg(0), c.str(1))) },
      "viewCompleted": { c in view(R.queueView(c.arg(0), c.str(1))) },
      "weekTally": { c in let t = R.weekTally(c.arg(0), c.str(1)); return .object(["done": .num(Double(t.done)), "planned": .num(Double(t.planned))]) },
      "scheduleModeOf": { c in .string(R.scheduleModeOf(c.arg(0))) },
      "queueRecovery": { c in .bool(R.queueRecovery(c.arg(0))) },
      "rotationIds": { c in .array(R.rotationIds(c.arg(0))) },
      "effectiveRoutineIds": { c in .array(R.effectiveRoutineIds(c.arg(0), c.str(1), today: c.str(2))) },
      "effectiveCompleted": { c in .array(R.effectiveRoutineIds(c.arg(0), c.str(1), today: c.str(2))) },
      "startPass": { c in mut(R.startPass(S(c), today: c.str(1), now: n(c, 2))) },
      "saveRotation": { c in mut(R.saveRotation(S(c), ids: c.arg(1)?.array ?? [], label: c.arg(2) ?? .string(""), today: c.str(3), now: n(c, 4), newId: "<uid>")) },
      "saveCompleted": { c in mut(R.saveRotation(S(c), ids: c.arg(1)?.array ?? [], label: c.arg(2) ?? .string(""), today: c.str(3), now: n(c, 4), newId: "<uid>")) },
      "stopPass": { c in mut(R.stopPass(S(c), today: c.str(1))) },
      "chooseRotation": { c in mut(R.chooseRotation(S(c), today: c.str(1), now: n(c, 2))) },
      "chooseFixedWeek": { c in mut(R.chooseFixedWeek(S(c), today: c.str(1))) },
      "startNewPass": { c in mut(R.startNewPass(S(c), today: c.str(1), now: n(c, 2))) },
      "refillAfter": { c in mut(R.refillAfter(S(c), c.arg(1) ?? .null, today: c.str(2), now: n(c, 3))) },
      "refillCompleted": { c in mut(R.refillAfter(S(c), c.arg(1) ?? .null, today: c.str(2), now: n(c, 3))) },
      "refillIfComplete": { c in mut(R.refillIfComplete(S(c), today: c.str(1), now: n(c, 2))) },
      "refillIfCompleted": { c in mut(R.refillIfComplete(S(c), today: c.str(1), now: n(c, 2))) },
    ])
  }
}
