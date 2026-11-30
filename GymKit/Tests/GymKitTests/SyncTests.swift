import Foundation
import Testing
@testable import GymKit

/// What the phone changes, kept as operations, and played onto whatever the server holds (docs/PLAN.md §0).
@Suite struct SyncReplayTests {
  static let w1: Obj = ["id": .string("w1"), "d": .string("2026-11-24"), "name": .string("Pull")]
  static let op = Sync.finishedOp(workout: w1, exWeightsBefore: ["0025": .object(["w": .num(60)])],
                                  exWeightsAfter: ["0025": .object(["w": .num(62.5), "d": .string("2026-11-24")]), "0047": .object(["w": .num(40)])])

  @Test func aFinishedWorkoutKeepsOnlyTheWeightsItRaised() {
    #expect(Self.op["kind"] == .string("finished"))
    #expect(Self.op["exWeights"]?.object?.keys.sorted() == ["0025", "0047"])
  }

  @Test func replayAddsTheWorkoutOnceAndKeepsWhatTheServerHas() {
    let server: Obj = ["_rev": .num(7), "_wid": .string("abc"), "webOnly": .string("keep me"),
                       "workouts": .array([.object(["id": .string("w0")])]),
                       "exWeights": .object(["0025": .object(["w": .num(65)]), "0099": .object(["w": .num(20)])])]
    let once = Sync.replay([Self.op], onto: server)
    let twice = Sync.replay([Self.op, Self.op], onto: server)
    #expect(once == twice)                                                   // played twice, still one workout
    #expect(JS.arrayOf(once["workouts"]).map { JS.string($0["id"]) } == ["w0", "w1"])
    #expect(once["webOnly"] == .string("keep me"))
    #expect(once["exWeights"]?["0025"]?["w"] == .num(65))                    // the web went higher since: kept
    #expect(once["exWeights"]?["0047"]?["w"] == .num(40), "\(String(describing: once["exWeights"]))")
    #expect(once["exWeights"]?["0099"]?["w"] == .num(20))
  }

  @Test func whatIsPushedLeavesTheRunningSessionOnThePhone() {
    let doc: Obj = ["active": .object(["id": .string("a")]), "unit": .string("kg")]
    #expect(Sync.forPush(doc)["active"] == nil)
    let adopted = Sync.adopt(server: ["unit": .string("kg"), "web": .bool(true)], local: doc)
    #expect(adopted["active"] == doc["active"] && adopted["web"] == .bool(true))
  }

  @Test func addressesBecomeServerURLs() {
    #expect(ServerLink.url(from: "csodabogar2.tailbd3336.ts.net:8081")?.absoluteString == "https://csodabogar2.tailbd3336.ts.net:8081")
    #expect(ServerLink.url(from: " https://x.example/ ")?.absoluteString == "https://x.example")
    #expect(ServerLink.url(from: "http://192.168.1.20:8080")?.absoluteString == "http://192.168.1.20:8080")
    #expect(ServerLink.url(from: "") == nil)
  }
}

/// The phone against a fake of the server (api/server.js PUT /api/data's rules: a write over a revision other than
/// the current one is a 409 that carries the current document).
@Suite(.serialized) struct SyncServerTests {
  static let base = URL(string: "https://gym.test")!

  func link(token: String? = "tok") -> ServerLink { ServerLink(base: Self.base, token: token, session: FakeServer.session) }

  @Test func pairingTradesTheCodeForAToken() async throws {
    FakeServer.reset()
    let paired = try await ServerLink.redeem(base: Self.base, code: " ab12cd ", session: FakeServer.session)
    #expect(paired.token == "tok" && paired.account == ServerLink.Account(id: "u1", name: "Ákos"))
    #expect(FakeServer.log.last == "POST /api/pair/redeem AB12CD")
    await #expect(throws: ServerLink.Failure.badCode) { try await ServerLink.redeem(base: Self.base, code: "nope", session: FakeServer.session) }
  }

  @Test func aRefusedTokenSaysSo() async throws {
    FakeServer.reset()
    await #expect(throws: ServerLink.Failure.unauthorized) { try await link(token: "old").pull() }
  }

  @Test func meHandsBackARenewedToken() async throws {
    FakeServer.reset()
    FakeServer.renew = "tok2"
    #expect(try await link().me().token == "tok2")
    FakeServer.renew = nil
    #expect(try await link().me().token == nil)
    #expect(try await link().me().account.id == "u1")
  }

  @Test func nothingToSendAndNothingNewIsOneSmallRequest() async throws {
    FakeServer.reset()
    let local: Obj = ["_rev": .num(3), "_wid": .string("w-3")]
    FakeServer.doc = local
    let out = try await Sync.run(link(), local: local, ops: [])
    #expect(!out.changed && out.sent == 0)
    #expect(FakeServer.log == ["GET /api/data/rev"])
  }

  @Test func aNewerServerDocumentComesDownAndKeepsTheRunningSession() async throws {
    FakeServer.reset()
    FakeServer.doc = ["_rev": .num(5), "_wid": .string("w-5"), "routines": .array([.object(["id": .string("r1")])])]
    let local: Obj = ["_rev": .num(3), "active": .object(["id": .string("a")])]
    let out = try await Sync.run(link(), local: local, ops: [])
    #expect(out.changed && out.doc["_rev"] == .num(5) && out.doc["routines"] == FakeServer.doc["routines"])
    #expect(out.doc["active"] == local["active"])
  }

  @Test func aConflictIsPlayedAgainOntoTheServersNewerCopy() async throws {
    FakeServer.reset()
    FakeServer.doc = ["_rev": .num(4), "_wid": .string("w-4"), "workouts": .array([])]
    // the web writes between the phone's read and its write: the first PUT is a 409
    FakeServer.beforePut = { FakeServer.doc["routines"] = .array([.object(["id": .string("web")])]); FakeServer.bump() }
    let out = try await Sync.run(link(), local: ["_rev": .num(4)], ops: [SyncReplayTests.op])
    #expect(FakeServer.log.filter { $0.hasPrefix("PUT") } == ["PUT /api/data base 4 → 409", "PUT /api/data base 5 → 200"])
    #expect(out.sent == 1 && out.changed)
    #expect(JS.arrayOf(FakeServer.doc["workouts"]).count == 1)               // the phone's workout
    #expect(FakeServer.doc["routines"] == .array([.object(["id": .string("web")])]))  // and the web's routine
    #expect(FakeServer.doc["active"] == nil)
    #expect(out.doc["_rev"] == FakeServer.doc["_rev"] && out.doc["_wid"] == FakeServer.doc["_wid"])
  }

  @Test func aServerRestoredFromAnOlderBackupIsRefusedByItsWriteId() async throws {
    FakeServer.reset()
    // same revision number, different document (the server went back in time): the phone must not write over it blind
    FakeServer.doc = ["_rev": .num(4), "_wid": .string("restored")]
    let out = try await Sync.run(link(), local: ["_rev": .num(4), "_wid": .string("mine")], ops: [SyncReplayTests.op])
    #expect(out.sent == 1)
    #expect(FakeServer.log.contains("GET /api/data"))                        // read before writing, never blind
    #expect(JS.arrayOf(FakeServer.doc["workouts"]).count == 1)
  }
}

/// A fake of the parts of api/server.js the phone uses, behind a URLProtocol.
final class FakeServer: URLProtocol, @unchecked Sendable {
  nonisolated(unsafe) static var doc: Obj = [:]
  nonisolated(unsafe) static var log: [String] = []
  nonisolated(unsafe) static var renew: String?
  nonisolated(unsafe) static var beforePut: (() -> Void)?
  static let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.protocolClasses = [FakeServer.self]
    return URLSession(configuration: c)
  }()

  static func reset() { doc = [:]; log = []; renew = nil; beforePut = nil }
  static func bump() {
    let rev = JS.number(doc["_rev"]) + 1
    doc["_rev"] = .num(rev); doc["_wid"] = .string("w-\(Int(rev))")
  }

  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}

  override func startLoading() {
    let r = request
    let path = r.url!.path, method = r.httpMethod ?? "GET"
    let body = r.httpBodyStream.map { s -> Data in
      s.open(); defer { s.close() }
      var d = Data(); var buf = [UInt8](repeating: 0, count: 65536)
      while s.hasBytesAvailable { let n = s.read(&buf, maxLength: buf.count); if n <= 0 { break }; d.append(buf, count: n) }
      return d
    } ?? r.httpBody ?? Data()
    let json = (try? JSON(data: body)) ?? .null
    let authed = r.value(forHTTPHeaderField: "Authorization") == "Bearer tok"
    func reply(_ status: Int, _ obj: JSON) {
      let resp = HTTPURLResponse(url: r.url!, statusCode: status, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
      client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
      client?.urlProtocol(self, didLoad: obj.data())
      client?.urlProtocolDidFinishLoading(self)
    }
    switch (method, path) {
    case ("POST", "/api/pair/redeem"):
      let code = JS.string(json["code"])
      Self.log.append("POST /api/pair/redeem \(code)")
      code == "AB12CD" ? reply(200, .object(["token": .string("tok"), "user": .object(["id": .string("u1"), "name": .string("Ákos")])])) : reply(400, .object(["code": .string("pair-invalid")]))
    case _ where !authed:
      Self.log.append("\(method) \(path) 401"); reply(401, .object(["error": .string("not signed in")]))
    case ("GET", "/api/me"):
      Self.log.append("GET /api/me")
      var o: Obj = ["user": .object(["id": .string("u1"), "name": .string("Ákos")])]
      if let t = Self.renew { o["token"] = .string(t) }
      reply(200, .object(o))
    case ("GET", "/api/data/rev"):
      Self.log.append("GET /api/data/rev")
      var o: Obj = ["rev": Self.doc["_rev"] ?? .num(0)]
      if let w = Self.doc["_wid"] { o["wid"] = w }
      reply(200, .object(o))
    case ("GET", "/api/data"):
      Self.log.append("GET /api/data")
      reply(200, .object(["state": .object(Self.doc), "rev": Self.doc["_rev"] ?? .num(0)]))
    case ("PUT", "/api/data"):
      Self.beforePut?(); Self.beforePut = nil
      let baseRev = json["baseRev"], baseWid = json["baseWid"]?.string
      let cur = JS.number(Self.doc["_rev"])
      if let baseRev, JS.number(baseRev) != cur || (baseWid != nil && Self.doc["_wid"] != nil && .string(baseWid!) != Self.doc["_wid"]) {
        Self.log.append("PUT /api/data base \(Int(JS.number(baseRev))) → 409")
        reply(409, .object(["error": .string("conflict"), "rev": .num(cur), "state": .object(Self.doc)]))
        return
      }
      Self.log.append("PUT /api/data base \(Int(JS.number(baseRev))) → 200")
      var s = JS.objectOf(json["state"]); s["active"] = nil
      Self.doc = s; Self.doc["_rev"] = .num(cur); Self.bump()
      reply(200, .object(["ok": .bool(true), "rev": Self.doc["_rev"]!, "wid": Self.doc["_wid"]!]))
    default:
      reply(404, .object([:]))
    }
  }
}

/// The operations not yet on the server, kept in a file beside the document: they must outlive the app being killed.
@Suite struct OpLogTests {
  @Test func savedOperationsComeBackAndAMissingFileIsNone() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("oplog-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let log = OpLog(url: dir.appendingPathComponent("ops.json"))
    #expect(try log.load() == OpLog.Contents(owner: nil, ops: []))
    let owner = OpLog.Owner(server: "https://gym.test", userId: "u1", account: "Ákos")
    try log.save(OpLog.Contents(owner: owner, ops: [SyncReplayTests.op, SyncReplayTests.op]))
    #expect(try log.load() == OpLog.Contents(owner: owner, ops: [SyncReplayTests.op, SyncReplayTests.op]))
    try log.save(OpLog.Contents(owner: owner, ops: []))
    #expect(try log.load().ops.isEmpty)
    // the first builds wrote a bare list, with no account
    try JSON.array([SyncReplayTests.op]).data().write(to: log.url)
    #expect(try log.load() == OpLog.Contents(owner: nil, ops: [SyncReplayTests.op]))
    // a file that is there and cannot be read is not "nothing queued"
    try Data("[{".utf8).write(to: log.url)
    #expect(throws: OpLog.Failure.self) { try log.load() }
  }
}
