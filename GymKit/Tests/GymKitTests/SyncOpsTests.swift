import Foundation
import Testing
@testable import GymKit

/// The edits the screens make, as operations played onto whatever the server holds (Sync.replay).
@Suite struct SyncOpsTests {
  let doc: Obj = [
    "restSec": JSON.num(90), "webOnly": .string("kept"),
    "routines": .array([.object(["id": .string("r1"), "name": .string("Push")]), .object(["id": .string("r2"), "name": .string("Pull")])]),
    "workouts": .array([.object(["id": .string("w1"), "d": .string("2026-11-01")]), .object(["d": .string("2026-11-02"), "start": .num(5)])]),
    "bodyweight": .array([.object(["d": .string("2026-11-01"), "w": .num(80)])]),
    "week": .object(["1": .string("r1")]),
  ]

  @Test func aSettingIsSetOrCleared() {
    #expect(Sync.replay([Sync.setOp("restSec", .num(120))], onto: doc)["restSec"] == .num(120))
    #expect(Sync.replay([Sync.setOp("restSec", nil)], onto: doc)["restSec"] == nil)
    #expect(Sync.replay([Sync.setOp("restSec", .num(120))], onto: doc)["webOnly"] == .string("kept"))
  }

  @Test func oneKeyOfAMapIsSetOrCleared() {
    let set = Sync.replay([Sync.setKeyOp("week", "3", .array([.string("r1"), .string("r2")]))], onto: doc)
    #expect(set["week"] == JSON.object(["1": .string("r1"), "3": .array([.string("r1"), .string("r2")])]))
    #expect(Sync.replay([Sync.setKeyOp("week", "1", nil)], onto: doc)["week"] == JSON.object([:]))
    #expect(Sync.replay([Sync.setKeyOp("exNotes", "0025", .string("elbows in"))], onto: doc)["exNotes"] == JSON.object(["0025": .string("elbows in")]))
  }

  @Test func anEntryIsAddedReplacedOrRemovedByTheWebsKey() {
    let renamed = Sync.replay([Sync.upsertOp("routines", .object(["id": .string("r2"), "name": .string("Pull B")]))], onto: doc)
    #expect(JS.arrayOf(renamed["routines"]).map { JS.string($0["name"]) } == ["Push", "Pull B"], "replaced in place")
    let added = Sync.replay([Sync.upsertOp("routines", .object(["id": .string("r3"), "name": .string("Legs")]))], onto: doc)
    #expect(JS.arrayOf(added["routines"]).count == 3)
    let gone = Sync.replay([Sync.removeOp("workouts", "2026-11-02|5")], onto: doc)
    #expect(JS.arrayOf(gone["workouts"]).map { Sync.workoutKey($0) } == ["w1"], "an id-less workout by day|start")
    // weigh-ins are one a day: the key is the day
    let bw = Sync.replay([Sync.upsertOp("bodyweight", .object(["d": .string("2026-11-01"), "w": .num(79.5)]))], onto: doc)
    #expect(JS.arrayOf(bw["bodyweight"]) == [.object(["d": .string("2026-11-01"), "w": .num(79.5)])])
    #expect(JS.arrayOf(Sync.replay([Sync.removeOp("bodyweight", "2026-11-01")], onto: doc)["bodyweight"]).isEmpty)
  }

  @Test func playedTwiceTheyChangeNothingMore() {
    let ops = [Sync.setOp("restSec", .num(60)), Sync.setKeyOp("week", "2", .string("r2")), Sync.removeOp("routines", "r1"),
               Sync.upsertOp("bodyweight", .object(["d": .string("2026-11-03"), "w": .num(81)]))]
    #expect(Sync.replay(ops, onto: doc) == Sync.replay(ops + ops, onto: doc))
  }

  @Test func removingSomethingTheServerNoLongerHasChangesNothing() {
    // the web deleted r9 meanwhile: removing it again is nothing, and the list keeps its order
    let d = Sync.replay([Sync.removeOp("routines", "r9")], onto: doc)
    #expect(d["routines"] == doc["routines"])
  }

  @Test func anEditOfARoutineTheServerNoLongerHasIsDropped() {
    // The editor's own Save (RoutineDraft) for r2, which the web deleted meanwhile: r2 stays deleted.
    var draft = RoutineDraft(base: JS.arrayOf(doc["routines"])[1].object, id: "r2")
    draft.draft["name"] = .string("Pull B")
    var webDeleted = doc; webDeleted["routines"] = .array([JS.arrayOf(doc["routines"])[0]])
    #expect(Sync.replay([draft.saveOp], onto: webDeleted)["routines"] == webDeleted["routines"])
  }
}

/// The rotation's changes are commands, run on whatever copy they reach (the web may have moved the pass meanwhile).
@Suite struct SyncRotationOpsTests {
  static let S: Obj = [
    "routines": .array([.object(["id": .string("rA"), "name": .string("Anterior")]), .object(["id": .string("rP"), "name": .string("Posterior")])]),
    "rotation": .object(["id": .string("rot"), "sequence": .array([.string("rA"), .string("rP")]), "label": .string("A/P")]),
    "queue": .object(["ids": .array([.string("rA"), .string("rP")]), "since": .num(100), "startsOn": .string("2026-11-01"), "label": .string("A/P"), "rotationId": .string("rot")]),
    "workouts": .array([.object(["id": .string("w1"), "d": .string("2026-11-02"), "start": .num(200), "routineIds": .array([.string("rA")])]),
                        .object(["id": .string("w2"), "d": .string("2026-11-04"), "start": .num(300), "routineIds": .array([.string("rP")])])]),
    "dayPlan": .object([:]), "week": .object([:]),
  ]

  @Test func aRefillIsTheWebsOwnOnTheCopyItReaches() {
    let w2 = JS.arrayOf(Self.S["workouts"])[1]
    let direct = Rotation.refillAfter(Self.S, w2, today: "2026-11-04", now: 400)
    #expect(direct.1, "the pass was complete")
    #expect(Sync.replay([Sync.refillOp("w2", today: "2026-11-04", now: 400)], onto: Self.S) == direct.0)
    #expect(Sync.replay([Sync.refillOp("nope", today: "2026-11-04", now: 400)], onto: Self.S) == Self.S, "a workout the copy does not have: nothing")
  }

  @Test func rotationCommandsRunTheirFunction() {
    let ids: [JSON] = [.string("rP"), .string("rA")]
    #expect(Sync.replay([Sync.rotationOp("save", ids: ids, label: .string("P/A"), today: "2026-11-05", now: 500, newId: "n")], onto: Self.S)
            == Rotation.saveRotation(Self.S, ids: ids, label: .string("P/A"), today: "2026-11-05", now: 500, newId: "n"))
    #expect(Sync.replay([Sync.rotationOp("choose", today: "2026-11-05", now: 500)], onto: Self.S) == Rotation.chooseRotation(Self.S, today: "2026-11-05", now: 500).0)
    #expect(Sync.replay([Sync.rotationOp("fixedWeek", today: "2026-11-05", now: 500)], onto: Self.S) == Rotation.chooseFixedWeek(Self.S, today: "2026-11-05"))
    #expect(Sync.replay([Sync.rotationOp("newPass", today: "2026-11-05", now: 500)], onto: Self.S) == Rotation.startNewPass(Self.S, today: "2026-11-05", now: 500))
  }

  @Test func aNewPassCountsTheSessionRunningOnThePhone() {
    // The phone's session started before "start over": that session counts for the new pass, on the server too,
    // where the running session never is.
    let active: JSON = .object(["start": .num(450), "routineIds": .array([.string("rA")])])
    var phone = Self.S; phone["active"] = active
    let op = Sync.rotationOp("newPass", today: "2026-11-05", now: 500, active: active)
    let onServer = Sync.replay([op], onto: Self.S)
    #expect(onServer["queue"] == Rotation.startNewPass(phone, today: "2026-11-05", now: 500)["queue"])
    #expect(onServer["active"] == nil)
  }
}
