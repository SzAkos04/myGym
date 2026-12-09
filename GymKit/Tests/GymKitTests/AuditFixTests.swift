import Foundation
import Testing
@testable import GymKit

/// The November 2026 audit's bugs that live in GymKit's logic, by their number (the store's are in StoreSyncTests).
@Suite struct AuditFixTests {
  static func kg(_ op: JSON) -> JSON { var o = JS.objectOf(op); o["unit"] = .string("kg"); return .object(o) }
  static func lb(_ op: JSON) -> JSON { var o = JS.objectOf(op); o["unit"] = .string("lb"); return .object(o) }
  static func session(_ w: Double) -> Obj {
    ["id": .string("w1"), "d": .string("2026-11-25"), "start": .num(1), "end": .num(2), "vol": .num(w * 5),
     "entries": .array([.object(["id": .string("0025"), "sets": .array([.object(["w": .num(w), "r": .num(5), "done": .bool(true)])])])])]
  }
  /// A weigh-in as the app used to queue it (one a day, with when it was entered). The app writes none now, but one
  /// queued before the update, or kept in an old operation log, must still replay and reach the server.
  static func queuedWeighIn(_ iso: String, _ w: Double, now: Double) -> JSON {
    Sync.upsertOp("bodyweight", .object(["d": .string(iso), "w": .num(w), "t": .num(now)]))
  }
  static func firstSet(_ w: JSON?) -> JSON? { JS.arrayOf(JS.arrayOf(w?["entries"]).first?["sets"]).first?["w"] }

  // MARK: 8. weights written in one unit, arriving at a profile switched to the other

  @Test func bug08_aWeighInKeepsItsBodyWeightAcrossAUnitSwitch() {
    let inKg = Self.kg(AuditFixTests.queuedWeighIn("2026-11-25", 80, now: 1))
    let lbDoc: Obj = ["unit": .string("lb"), "bodyweight": .array([])]
    let out = Sync.replay([inKg], onto: lbDoc)
    #expect(JS.arrayOf(out["bodyweight"]).first?["w"] == .num(176.4), "units.js convertBodyWeight: to the tenth")
    #expect(Sync.replay([inKg, inKg], onto: lbDoc) == out, "played again: the same")
    let inLb = Self.lb(AuditFixTests.queuedWeighIn("2026-11-25", 176.4, now: 1))
    #expect(JS.arrayOf(Sync.replay([inLb], onto: ["unit": .string("kg")])["bodyweight"]).first?["w"] == .num(80))
    #expect(JS.arrayOf(Sync.replay([inLb], onto: [:])["bodyweight"]).first?["w"] == .num(80), "no unit is kg")
  }

  @Test func bug08_aFinishedWorkoutKeepsItsLoadsAcrossAUnitSwitch() {
    let op = Self.kg(Sync.finishedOp(workout: Self.session(100), exWeightsBefore: [:], exWeightsAfter: ["0025": .object(["w": .num(100), "d": .string("2026-11-25")])]))
    let lbDoc: Obj = ["unit": .string("lb"), "exWeights": .object(["0025": .object(["w": .num(200)])])]
    let out = Sync.replay([op], onto: lbDoc)
    let w = JS.arrayOf(out["workouts"]).first
    #expect(Self.firstSet(w) == .num(220.5), "units.js convertWeight: to the half pound")
    #expect(w?["vol"] == .num(1102.5), "the cached volume follows the sets")
    #expect(out["exWeights"]?["0025"]?["w"] == .num(220.5), "and beats the 200 lb the web had")
    #expect(Sync.replay([op, op], onto: lbDoc) == out)
    let back = Self.lb(Sync.finishedOp(workout: Self.session(220.5), exWeightsBefore: [:], exWeightsAfter: [:]))
    #expect(Self.firstSet(JS.arrayOf(Sync.replay([back], onto: ["unit": .string("kg")])["workouts"]).first) == .num(100))
    // the same unit: untouched
    #expect(Self.firstSet(JS.arrayOf(Sync.replay([op], onto: ["unit": .string("kg")])["workouts"]).first) == .num(100))
  }

  @Test func bug08_theRunningSessionFollowsTheServersUnit() {
    let local: Obj = ["unit": .string("kg"), "active": .object(Self.session(100))]
    let adopted = Sync.adopt(server: ["unit": .string("lb")], local: local)
    #expect(Self.firstSet(adopted["active"]) == .num(220.5))
    let back = Sync.adopt(server: ["unit": .string("kg")], local: ["unit": .string("lb"), "active": adopted["active"]!])
    #expect(Self.firstSet(back["active"]) == .num(100))
  }

  @Test func bug08_anOperationFromBeforeUnitsWereNotedIsTakenAsItIs() {
    let old = AuditFixTests.queuedWeighIn("2026-11-25", 80, now: 1)
    #expect(JS.arrayOf(Sync.replay([old], onto: ["unit": .string("lb")])["bodyweight"]).first?["w"] == .num(80))
  }

  // MARK: 9. the routine editor's Save

  static let pull: Obj = ["id": .string("r2"), "name": .string("Pull"), "ex": .array([.object(["id": .string("0027"), "sets": .num(3)])])]

  @Test func bug09_anEditOfARoutineTheWebDeletedLeavesItDeleted() {
    var d = RoutineDraft(base: Self.pull, id: "r2")
    d.draft["name"] = .string("Pull B")
    let server: Obj = ["routines": .array([.object(["id": .string("r1"), "name": .string("Push")])])]
    #expect(Sync.replay([d.saveOp], onto: server)["routines"] == server["routines"])
  }

  @Test func bug09_anEditKeepsAFieldTheWebAddedMeanwhile() {
    var d = RoutineDraft(base: Self.pull, id: "r2")
    d.draft["name"] = .string("Pull B")
    var webs = Self.pull; webs["color"] = .string("teal")
    let out = JS.arrayOf(Sync.replay([d.saveOp], onto: ["routines": .array([.object(webs)])])["routines"])
    #expect(out == [.object(["id": .string("r2"), "name": .string("Pull B"), "ex": Self.pull["ex"]!, "color": .string("teal")])])
    // a field the editor itself removed goes
    var cleared = RoutineDraft(base: Self.pull, id: "r2"); cleared.draft["ex"] = nil
    #expect(JS.arrayOf(Sync.replay([cleared.saveOp], onto: ["routines": .array([.object(webs)])])["routines"]).first?["ex"] == nil)
  }

  @Test func bug09_aNewRoutineIsAdded() {
    var d = RoutineDraft(base: nil, id: "r9")
    d.draft["name"] = .string("Legs")
    #expect(JS.arrayOf(Sync.replay([d.saveOp], onto: [:])["routines"]) == [.object(["id": .string("r9"), "name": .string("Legs")])])
  }

  // MARK: 11. a week start the app cannot use

  static let odd = #"{"workouts":[],"routines":[{"id":"r","ex":[]}],"weekStart":1e30}"#

  @Test func bug11_aWeekStartOutOfRangeIsMonday() throws {
    let imported = try Backup.read(Data(Self.odd.utf8))
    let fromServer = Sync.adopt(server: try #require(JSON(data: Data(Self.odd.utf8)).object), local: [:])
    for doc in [imported.raw, fromServer] {
      let days = Today.weekDays(.object(doc), "2026-11-26")           // a Thursday
      #expect(days.first?.iso == "2026-11-23" && days.count == 7)
      #expect(Today.streakWeeks(.object(doc), "2026-11-26") == 0)
      #expect(Today.monthDays(.object(doc), "2026-11-26").offset == 6, "November 2026 starts on a Sunday: six empty cells from Monday")
    }
    for (raw, monday) in [(nil, true), (JSON.num(0), false), (.num(1), true), (.num(-1e30), true), (.string("0"), true), (.num(.nan), true)] as [(JSON?, Bool)] {
      var S: Obj = ["workouts": .array([])]; S["weekStart"] = raw
      #expect(Today.weekDays(.object(S), "2026-11-26").first?.iso == (monday ? "2026-11-23" : "2026-11-22"), "\(String(describing: raw))")
      #expect(Dates.weekStartOf(.object(S)) == (monday ? 1 : 0))
    }
  }

  // MARK: 17. volume in the profile's unit

  @Test func bug17_volumeIsShownInTheProfilesUnit() {
    let kg = Stats.volumeScale("kg"), lb = Stats.volumeScale("lb")
    // the same physical volume: 453.59237 kg = 1000 lb
    #expect(kg.label == "t" && Labels.num(.num(453.59237 / kg.divisor)) == "0.5")
    #expect(lb.label == "k lb" && Labels.num(.num(1000 / lb.divisor)) == "1")
    #expect(Stats.volumeText(1000, unit: "lb") == "1 k lb" && Stats.volumeText(453.59237, unit: "kg") == "0.5 t")
  }

  // MARK: 18. counts and their words

  @Test func bug18_waitingCountsChangesNotWorkouts() {
    #expect(Labels.waitingBanner(1) == "1 change not on the server yet")
    #expect(Labels.waitingBanner(2) == "2 changes not on the server yet")
    #expect(Labels.count(1, "change", "changes") == "1 change")
  }

  @Test func bug18_theMonthCardCountsDaysAndSaysDays() {
    let S: JSON = .object(["workouts": .array([.object(["id": .string("a"), "d": .string("2026-11-20")]), .object(["id": .string("b"), "d": .string("2026-11-20")])])])
    let tally = Today.monthTally(Today.monthDays(S, "2026-11-26").days)
    #expect(tally.text == "1 day" && tally.accessibility == "Trained on 1 day this month")
    let two: JSON = .object(["workouts": .array([.object(["d": .string("2026-11-20")]), .object(["d": .string("2026-11-21")])])])
    #expect(Today.monthTally(Today.monthDays(two, "2026-11-26").days).text == "2 days")
  }
}
