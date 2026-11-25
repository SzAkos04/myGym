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

  @Test func anEditOfSomethingTheServerNoLongerHasIsDropped() {
    // the web deleted r2 meanwhile: removing it again is nothing, and the list keeps its order
    let d = Sync.replay([Sync.removeOp("routines", "r9")], onto: doc)
    #expect(d["routines"] == doc["routines"])
  }
}
