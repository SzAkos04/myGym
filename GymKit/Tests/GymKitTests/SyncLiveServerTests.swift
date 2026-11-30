import Foundation
import Testing
@testable import GymKit

/// The phone and the web against the real myGym API, run locally by scripts/sync-it.sh (skipped otherwise):
/// the web writes between the phone's read and its write, deletes a routine, keeps fields the phone knows nothing
/// of; the phone's workout must land, and nothing of the web's may be lost or come back.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["MYGYM_IT_URL"] != nil))
struct SyncLiveServerTests {
  let env = ProcessInfo.processInfo.environment
  var base: URL { URL(string: env["MYGYM_IT_URL"]!)! }

  /// The web app's side: the signed-in browser's cookie, a GET and a PUT over the revision it read.
  func web(_ method: String, _ body: JSON? = nil) async throws -> JSON {
    var r = URLRequest(url: base.appendingPathComponent("/api/data"))
    r.httpMethod = method
    r.setValue(env["MYGYM_IT_COOKIE"], forHTTPHeaderField: "Cookie")
    if let body { r.httpBody = body.data(); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
    let (data, resp) = try await URLSession.shared.data(for: r)
    #expect((resp as? HTTPURLResponse)?.statusCode == 200, "\(method): \(String(data: data, encoding: .utf8) ?? "")")
    return try JSON(data: data)
  }
  /// A pairing code from the web's Settings (one pending per profile, so each test asks when it needs it).
  func pairCode() async throws -> String {
    var r = URLRequest(url: base.appendingPathComponent("/api/pair/create"))
    r.httpMethod = "POST"
    r.setValue(env["MYGYM_IT_COOKIE"], forHTTPHeaderField: "Cookie")
    let (data, _) = try await URLSession.shared.data(for: r)
    return try #require(try JSON(data: data)["code"]?.string)
  }
  func webEdit(_ change: (inout Obj) -> Void) async throws {
    let got = try await web("GET")
    var s = JS.objectOf(got["state"])
    change(&s)
    var body: Obj = ["state": .object(s), "baseRev": got["rev"] ?? .num(0)]
    if let wid = s["_wid"] { body["baseWid"] = wid }
    _ = try await web("PUT", .object(body))
  }

  @Test func phoneAndWebTakeTurnsAndNothingIsLost() async throws {
    // The web sets the profile up, with a field this app has never heard of.
    let unknown: JSON = .object(["nested": .array([.num(1), .string("two"), .bool(true), .null]), "x": .number(0.1)])
    try await webEdit { s in
      s["unit"] = .string("kg")
      s["routines"] = .array([.object(["id": .string("r1"), "name": .string("Push"), "ex": .array([])]),
                              .object(["id": .string("r2"), "name": .string("Pull"), "ex": .array([])])])
      s["workouts"] = .array([])
      s["webOnly"] = unknown
    }

    // Pairing, then the phone's first read.
    let paired = try await ServerLink.redeem(base: base, code: try await pairCode())
    let link = ServerLink(base: base, token: paired.token)
    #expect(try await link.me().token == nil, "a fresh token is not renewed")
    var phone = try await Sync.run(link, local: [:], ops: []).doc
    #expect(JS.arrayOf(phone["routines"]).count == 2)

    // The phone finishes a workout offline; meanwhile the web renames a routine.
    phone["active"] = .object(["id": .string("running-here")])
    let op = Sync.finishedOp(workout: ["id": .string("w-phone"), "d": .string("2026-11-24"), "name": .string("Push")],
                             exWeightsBefore: [:], exWeightsAfter: ["0025": .object(["w": .num(62.5), "d": .string("2026-11-24")])])
    try await webEdit { s in
      var rs = JS.arrayOf(s["routines"]); var r = JS.objectOf(rs[0]); r["name"] = .string("Push A"); rs[0] = .object(r)
      s["routines"] = .array(rs)
    }
    let out = try await Sync.run(link, local: phone, ops: [op])
    #expect(out.sent == 1)
    phone = out.doc

    var server = JS.objectOf(try await web("GET")["state"])
    #expect(JS.arrayOf(server["workouts"]).map { JS.string($0["id"]) } == ["w-phone"])
    #expect(JS.string(server["routines"]?.array?.first?["name"]) == "Push A", "the web's rename survived the phone's write")
    #expect(server["webOnly"] == unknown, "a field the phone does not know went back exactly as it came")
    #expect(server["exWeights"]?["0025"]?["w"] == .num(62.5))
    #expect(server["active"] == nil && phone["active"]?["id"] == .string("running-here"), "the running session stays on the phone")

    // The web deletes a routine; the phone's next write must not bring it back.
    try await webEdit { s in s["routines"] = .array(JS.arrayOf(s["routines"]).filter { $0["id"] != .string("r2") }) }
    let op2 = Sync.finishedOp(workout: ["id": .string("w-phone-2"), "d": .string("2026-11-25"), "name": .string("Push")], exWeightsBefore: [:], exWeightsAfter: [:])
    _ = try await Sync.run(link, local: phone, ops: [op2])
    server = JS.objectOf(try await web("GET")["state"])
    #expect(JS.arrayOf(server["routines"]).map { JS.string($0["id"]) } == ["r1"], "the deleted routine stays deleted")
    #expect(JS.arrayOf(server["workouts"]).count == 2)

    // A phone with nothing to send and an up-to-date copy asks one small question.
    let fresh = try await Sync.run(link, local: [:], ops: []).doc
    let again = try await Sync.run(link, local: fresh, ops: [])
    #expect(!again.changed)
  }

  /// The screens' edits, played over the server's copy: the server records a removal (`deleted`) and stamps an edited
  /// routine and a changed setting, so the web's merge on another device will not bring the old ones back.
  @Test func editsFromThePhoneAreRecordedLikeTheWebsOwn() async throws {
    try await webEdit { s in
      s["routines"] = .array([.object(["id": .string("e1"), "name": .string("Keep"), "ex": .array([])]),
                              .object(["id": .string("e2"), "name": .string("Old name"), "ex": .array([])])])
      s["workouts"] = .array([.object(["id": .string("wx"), "d": .string("2026-11-01"), "name": .string("Gone"), "entries": .array([])])])
      s["restSec"] = .num(90)
    }
    let paired = try await ServerLink.redeem(base: base, code: try await pairCode())
    let link = ServerLink(base: base, token: paired.token)
    let phone = try await Sync.run(link, local: [:], ops: []).doc
    let ops = [Sync.removeOp("workouts", "wx"),
               Sync.upsertOp("routines", .object(["id": .string("e2"), "name": .string("New name"), "ex": .array([])])),
               Sync.setOp("restSec", .num(150)),
               Sync.upsertOp("bodyweight", .object(["d": .string("2026-11-25"), "w": .num(80.5)]))]
    let out = try await Sync.run(link, local: phone, ops: ops)
    #expect(out.sent == ops.count)
    let server = JS.objectOf(try await web("GET")["state"])
    #expect(JS.arrayOf(server["workouts"]).isEmpty)
    #expect(JS.number(server["deleted"]?["workouts"]?["wx"]) > 0, "the removal is on record: \(String(describing: server["deleted"]))")
    let e2 = JS.arrayOf(server["routines"]).first { $0["id"] == .string("e2") }
    #expect(e2?["name"] == .string("New name"))
    #expect(JS.number(e2?["_ts"]) > 0, "the edited routine is stamped")
    #expect(JS.arrayOf(server["routines"]).count == 2)
    #expect(server["restSec"] == .num(150))
    #expect(JS.number(server["edited"]?["restSec"]) > 0, "the setting change is stamped: \(String(describing: server["edited"]))")
    #expect(JS.arrayOf(server["bodyweight"]).count == 1)
  }
}
