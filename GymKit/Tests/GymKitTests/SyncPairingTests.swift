import Foundation
import Testing
@testable import GymKit

/// The first pairing of a phone that already has data (an imported backup, the demo, sessions logged before it was
/// connected): nothing of it may be lost, and nothing may land on the server without being asked for.
@Suite struct SyncPairingTests {
  static func w(_ id: String?, d: String, start: Double? = nil, entries: [JSON] = []) -> JSON {
    var o: Obj = ["d": .string(d), "name": .string("Push"), "entries": .array(entries)]
    if let id { o["id"] = .string(id) }
    if let start { o["start"] = .num(start) }
    return .object(o)
  }
  static func entry(_ id: String, _ w: Double) -> JSON {
    .object(["id": .string(id), "sets": .array([.object(["w": .num(w), "r": .num(5), "done": .bool(true)])])])
  }

  @Test func workoutsOnlyOnThePhoneAreFoundByIdOrByDayAndStart() {
    let server: Obj = ["workouts": .array([Self.w("a", d: "2026-11-01"), Self.w(nil, d: "2026-11-02", start: 100)])]
    let local: Obj = ["workouts": .array([
      Self.w("a", d: "2026-11-01"),                      // on both
      Self.w(nil, d: "2026-11-02", start: 100),          // on both, an older workout without an id
      Self.w(nil, d: "2026-11-03", start: 200),          // only here, without an id
      Self.w("b", d: "2026-11-04"),                      // only here
    ])]
    #expect(Sync.onlyHere(local: local, server: server).map { Sync.workoutKey($0) } == ["2026-11-03|200", "b"])
    #expect(Sync.onlyHere(local: server, server: server).isEmpty)
    #expect(Sync.onlyHere(local: [:], server: server).isEmpty)
  }

  @Test func uploadingAddsEachOnceAndRaisesOnlyTheWeightsTheyBeat() {
    let server: Obj = ["workouts": .array([Self.w(nil, d: "2026-11-02", start: 100)]),
                       "exWeights": .object(["0025": .object(["w": .num(80), "d": .string("2026-11-01")])])]
    let up = [Self.w(nil, d: "2026-11-03", start: 200, entries: [Self.entry("0025", 70), Self.entry("0047", 40)]),
              Self.w("b", d: "2026-11-04", entries: [Self.entry("0047", 45)])]
    let ops = Sync.uploadOps(up)
    let once = Sync.replay(ops, onto: server)
    #expect(once == Sync.replay(ops + ops, onto: server))
    #expect(JS.arrayOf(once["workouts"]).map { Sync.workoutKey($0) } == ["2026-11-02|100", "2026-11-03|200", "b"],
            "an id-less workout is added beside the server's id-less one, not taken for it")
    #expect(once["exWeights"]?["0025"]?["w"] == .num(80), "the server's heavier weight stays")
    #expect(once["exWeights"]?["0047"] == JSON.object(["w": .num(45), "d": .string("2026-11-04")]), "the heaviest upload, with its day")
  }

  @Test func theKeyIsTheWebsOwn() {
    // session-edit.js and history.js pinnedNoteFor: the id, else day|start.
    #expect(Sync.workoutKey(Self.w("x", d: "2026-11-01", start: 5)) == "x")
    #expect(Sync.workoutKey(Self.w(nil, d: "2026-11-01", start: 5)) == "2026-11-01|5")
    #expect(Sync.workoutKey(Self.w(nil, d: "2026-11-01")) == "2026-11-01|undefined")
  }
}

/// What the phone keeps after a sync, when the lifter kept going while it ran.
@Suite struct SyncSettleTests {
  static let op1 = Sync.finishedOp(workout: ["id": .string("w1"), "d": .string("2026-11-25")], exWeightsBefore: [:], exWeightsAfter: [:])
  static let op2 = Sync.finishedOp(workout: ["id": .string("w2"), "d": .string("2026-11-25")], exWeightsBefore: [:], exWeightsAfter: [:])

  @Test func aWorkoutFinishedWhileTheSyncRanStaysHereAndStaysQueued() {
    // The sync sent op1; meanwhile op2 was finished: the log now holds both, the document both workouts.
    let server: Obj = ["_rev": JSON.num(9), "routines": .array([.object(["id": .string("web")])]),
                       "workouts": .array([.object(["id": .string("w1"), "d": .string("2026-11-25")])])]
    let current: Obj = ["_rev": JSON.num(8), "active": .object(["id": .string("now")]),
                        "workouts": .array([.object(["id": .string("w1")]), .object(["id": .string("w2")])])]
    let out = Sync.settle(Sync.Outcome(doc: server, changed: true, sent: 1), current: current, ops: [Self.op1, Self.op2])
    #expect(out.remaining == [Self.op2])
    #expect(JS.arrayOf(out.doc["workouts"]).map { Sync.workoutKey($0) } == ["w1", "w2"])
    #expect(out.doc["routines"] == server["routines"] && out.doc["_rev"] == .num(9))
    #expect(out.doc["active"] == current["active"], "the session running now, not the one when the sync began")
  }

  @Test func nothingNewKeepsThePhonesDocumentAsItIs() {
    let current: Obj = ["_rev": JSON.num(3), "active": .object(["id": .string("now")]), "workouts": .array([])]
    let out = Sync.settle(Sync.Outcome(doc: ["_rev": JSON.num(3)], changed: false, sent: 0), current: current, ops: [Self.op2])
    #expect(out.doc == current && out.remaining == [Self.op2])
  }
}
