import Foundation

/// Sync with the myGym server without porting the web's merge (docs/PLAN.md §0): what the phone changes is kept as
/// operations; a push reads the server's document, plays the operations onto it and writes it back over exactly that
/// revision (`baseRev`, `baseWid`). The server then stamps the change itself (api/sync-stamps.js, a writer that does
/// not stamp), and a 409 hands back its newer copy to play the operations onto again. Nothing the phone does not
/// own is ever rebuilt, so the web's fields go back as they came.
public enum Sync {
  /// A finished workout: the workout itself, and the confirmed weights it raised (and only those).
  public static func finishedOp(workout: Obj, exWeightsBefore: Obj, exWeightsAfter: Obj) -> JSON {
    let raised = exWeightsAfter.filter { exWeightsBefore[$0.key] != $0.value }
    return .object(["kind": .string("finished"), "workout": .object(workout), "exWeights": .object(raised)])
  }

  // MARK: the edits the screens make

  /// A top-level setting (restSec, startFrom, …); nil removes it.
  public static func setOp(_ key: String, _ value: JSON?) -> JSON {
    var o: Obj = ["kind": .string("set"), "key": .string(key)]; o["value"] = value; return .object(o)
  }
  /// One key of a map kept per key (week, dayPlan, exNotes, barWeights); nil removes it.
  public static func setKeyOp(_ map: String, _ key: String, _ value: JSON?) -> JSON {
    var o: Obj = ["kind": .string("setKey"), "map": .string(map), "key": .string(key)]; o["value"] = value; return .object(o)
  }
  /// An entry of a list, added or replacing the one with its key (api/sync-stamps.js DEL_LISTS: id, a workout's
  /// id or day|start, a weigh-in's day).
  public static func upsertOp(_ list: String, _ entry: JSON) -> JSON {
    .object(["kind": .string("upsert"), "list": .string(list), "entry": entry])
  }
  public static func removeOp(_ list: String, _ key: String) -> JSON {
    .object(["kind": .string("remove"), "list": .string(list), "key": .string(key)])
  }
  /// The key an entry of `list` is known by, as the server's removal records know it.
  public static func entryKey(_ list: String, _ x: JSON?) -> String {
    switch list {
    case "workouts": return workoutKey(x)
    case "bodyweight", "measurements": return JS.string(x["d"])
    case "favEx": return JS.string(x)
    default: return JS.string(x["id"])
    }
  }

  /// The operations played onto a document: a workout added unless it is there already, a weight raised only where
  /// it beats what the document has (the web may have gone further meanwhile). Playing one twice changes nothing.
  public static func replay(_ ops: [JSON], onto doc: Obj) -> Obj {
    var out = doc
    for op in ops {
      switch op["kind"]?.string {
      case "set":
        out[JS.string(op["key"])] = JS.isNullish(op["value"]) ? nil : op["value"]
        continue
      case "setKey":
        let map = JS.string(op["map"])
        var m = JS.objectOf(out[map])
        m[JS.string(op["key"])] = JS.isNullish(op["value"]) ? nil : op["value"]
        out[map] = .object(m)
        continue
      case "upsert":
        let list = JS.string(op["list"])
        guard let entry = op["entry"] else { continue }
        let key = entryKey(list, entry)
        var xs = JS.arrayOf(out[list])
        if let i = xs.firstIndex(where: { entryKey(list, $0) == key }) { xs[i] = entry } else { xs.append(entry) }
        out[list] = .array(xs)
        continue
      case "remove":
        let list = JS.string(op["list"]), key = JS.string(op["key"])
        guard let xs = out[list]?.array else { continue }
        out[list] = .array(xs.filter { entryKey(list, $0) != key })
        continue
      case "finished": break
      default: continue
      }
      guard let w = op["workout"]?.object else { continue }
      var workouts = JS.arrayOf(out["workouts"])
      let key = workoutKey(.object(w))
      if !workouts.contains(where: { workoutKey($0) == key }) { workouts.append(.object(w)) }
      out["workouts"] = .array(workouts)
      var exW = JS.objectOf(out["exWeights"])
      for (id, v) in JS.objectOf(op["exWeights"]) {
        let cur = JS.or0(exW[id]?["w"])   // JS.number(nil) is NaN, like Number(undefined)
        if cur == 0 || Exercises.beatsWeight(.string(id), JS.number(v["w"]), cur) { exW[id] = v }
      }
      out["exWeights"] = .object(exW)
    }
    return out
  }

  /// Which workout this is, the way the web tells them apart (session-edit.js, history.js pinnedNoteFor): its id,
  /// else its day and start, for a workout logged before workouts had ids.
  public static func workoutKey(_ w: JSON?) -> String {
    !JS.isNullish(w["id"]) ? JS.string(w["id"]) : "\(JS.string(w["d"]))|\(JS.string(w["start"]))"
  }

  /// The workouts this phone has and the server does not, oldest first as they are stored.
  public static func onlyHere(local: Obj, server: Obj) -> [JSON] {
    let there = Set(JS.arrayOf(server["workouts"]).map(workoutKey))
    return JS.arrayOf(local["workouts"]).filter { !there.contains(workoutKey($0)) }
  }

  /// Uploading workouts the server has never seen (a first pairing): one `finished` operation each, carrying the
  /// confirmed weight its best set would make, which replay applies only where it beats the server's.
  public static func uploadOps(_ workouts: [JSON]) -> [JSON] {
    workouts.map { w in
      var raised: Obj = [:]
      for e in JS.arrayOf(w["entries"]) {
        let best = History.bestWeightForEntry(e)
        let key = JS.string(e["id"])
        guard best > 0, Exercises.beatsWeight(e["id"], best, JS.or0(raised[key]?["w"])) else { continue }
        var o: Obj = ["w": .num(best)]; o["d"] = w["d"]
        raised[key] = .object(o)
      }
      return finishedOp(workout: JS.objectOf(w), exWeightsBefore: [:], exWeightsAfter: raised)
    }
  }

  /// What goes to the server: everything but the session running on this phone (the server drops it anyway).
  public static func forPush(_ doc: Obj) -> Obj { var d = doc; d["active"] = nil; return d }

  /// The server's document as this phone's, with the session that is running here kept.
  public static func adopt(server: Obj, local: Obj) -> Obj { var d = server; d["active"] = local["active"]; return d }

  public struct Outcome: Sendable {
    public let doc: Obj; public let changed: Bool; public let sent: Int
    public init(doc: Obj, changed: Bool, sent: Int) { self.doc = doc; self.changed = changed; self.sent = sent }
  }

  /// What the phone keeps once a sync returns, when things went on here while it ran: the operations it sent leave
  /// the log (they are the oldest; newer ones were appended), what came down is taken with the session running
  /// now, and the operations still queued are played onto it again so a workout finished meanwhile stays shown.
  public static func settle(_ out: Outcome, current: Obj, ops: [JSON]) -> (doc: Obj, remaining: [JSON]) {
    let remaining = Array(ops.dropFirst(out.sent))
    guard out.changed else { return (current, remaining) }
    return (replay(remaining, onto: adopt(server: out.doc, local: current)), remaining)
  }

  /// One sync. With nothing to send: ask the revision, and read the document only when it moved. With operations:
  /// read, play them on, write over that revision; on a conflict, again on the copy the 409 carried (three tries).
  /// `sent` is how many of `ops` are now on the server (all or none); the caller drops that many from its log.
  public static func run(_ link: ServerLink, local: Obj, ops: [JSON]) async throws -> Outcome {
    if ops.isEmpty {
      let (rev, wid) = try await link.rev()
      if rev == JS.number(local["_rev"]) && (wid == nil || local["_wid"] == nil || .string(wid!) == local["_wid"]) {
        return Outcome(doc: local, changed: false, sent: 0)
      }
      return Outcome(doc: adopt(server: try await link.pull(), local: local), changed: true, sent: 0)
    }
    var base = try await link.pull()
    for _ in 0..<3 {
      let state = forPush(replay(ops, onto: base))
      switch try await link.push(state, baseRev: JS.or0(base["_rev"]), baseWid: base["_wid"]?.string) {  // an empty profile is revision 0
      case .saved(let rev, let wid):
        var d = state
        d["_rev"] = .num(rev)
        d["_wid"] = wid.map(JSON.string) ?? .null
        return Outcome(doc: adopt(server: d, local: local), changed: true, sent: ops.count)
      case .conflict(let newer):
        base = newer
      }
    }
    throw ServerLink.Failure.conflicting
  }
}

/// The myGym server's API as the phone uses it (api/server.js), signed in with the token pairing gave
/// (`Authorization: Bearer`, the paired-phone session of docs/MOBILE.md).
public struct ServerLink: Sendable {
  public enum Failure: Error, Equatable { case badCode, unauthorized, server(Int), badReply, conflicting }
  public enum Pushed: Sendable { case saved(rev: Double, wid: String?), conflict(Obj) }

  public let base: URL
  public let token: String?
  let session: URLSession

  public init(base: URL, token: String?, session: URLSession = .shared) {
    self.base = base; self.token = token; self.session = session
  }

  /// The address as typed: `https://` when it names no scheme (docs/MOBILE.md), no trailing slash.
  public static func url(from address: String) -> URL? {
    var s = address.trimmingCharacters(in: .whitespacesAndNewlines)
    while s.hasSuffix("/") { s.removeLast() }
    guard !s.isEmpty else { return nil }
    if !s.contains("://") { s = "https://" + s }
    guard let u = URL(string: s), u.host != nil else { return nil }
    return u
  }

  /// Pairing: the one-time code from the web's Settings → "Pair the mobile app" for a token (POST /api/pair/redeem).
  public static func redeem(base: URL, code: String, session: URLSession = .shared) async throws -> (token: String, name: String) {
    let link = ServerLink(base: base, token: nil, session: session)
    let (status, reply) = try await link.call("POST", "/api/pair/redeem", body: .object(["code": .string(code.trimmingCharacters(in: .whitespaces).uppercased())]))
    if status == 400 { throw Failure.badCode }
    guard status == 200, let token = reply["token"]?.string else { throw Failure.server(status) }
    return (token, JS.string(reply["user"]?["name"]))
  }

  /// Who the token belongs to; a new token when the old one is past half its life (GET /api/me), else nil.
  public func me() async throws -> String? {
    let (_, reply) = try await ok("GET", "/api/me")
    return reply["token"]?.string
  }

  public func rev() async throws -> (rev: Double, wid: String?) {
    let (_, reply) = try await ok("GET", "/api/data/rev")
    return (JS.number(reply["rev"]), reply["wid"]?.string)
  }

  /// The whole document, with its `_rev` and `_wid`.
  public func pull() async throws -> Obj {
    let (_, reply) = try await ok("GET", "/api/data")
    guard var state = reply["state"]?.object ?? (reply["state"] == .null ? [:] : nil) else { throw Failure.badReply }
    if state["_rev"] == nil { state["_rev"] = reply["rev"] ?? .num(0) }
    return state
  }

  /// A write over exactly this revision; a 409 carries the server's current document.
  public func push(_ state: Obj, baseRev: Double, baseWid: String?) async throws -> Pushed {
    var body: Obj = ["state": .object(state), "baseRev": .num(baseRev)]
    if let baseWid { body["baseWid"] = .string(baseWid) }
    let (status, reply) = try await call("PUT", "/api/data", body: .object(body))
    if status == 409, let s = reply["state"]?.object { return .conflict(s) }
    try check(status)
    return .saved(rev: JS.number(reply["rev"]), wid: reply["wid"]?.string)
  }

  private func ok(_ method: String, _ path: String) async throws -> (Int, JSON) {
    let r = try await call(method, path)
    try check(r.0)
    return r
  }

  private func check(_ status: Int) throws {
    if status == 401 { throw Failure.unauthorized }
    if !(200..<300).contains(status) { throw Failure.server(status) }
  }

  func call(_ method: String, _ path: String, body: JSON? = nil) async throws -> (Int, JSON) {
    var r = URLRequest(url: base.appendingPathComponent(path))
    r.httpMethod = method
    r.timeoutInterval = 30
    if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    if let body { r.httpBody = body.data(); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
    let (data, resp) = try await session.data(for: r)
    let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
    return (status, (try? JSON(data: data)) ?? .null)
  }
}

/// The operations not yet on the server (`Sync`), in a file beside the document, written whole each time.
public struct OpLog: Sendable {
  public let url: URL
  public init(url: URL) { self.url = url }

  public func load() -> [JSON] { (try? Data(contentsOf: url)).flatMap { try? JSON(data: $0) }?.array ?? [] }

  public func save(_ ops: [JSON]) throws {
    try JSON.array(ops).data().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
}
