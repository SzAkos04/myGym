import Foundation

/// Sync with the paired myGym server (GymKit Sync): what this phone saves goes to the server as operations played
/// onto the server's own document, and what the web changed comes down. The connection (server, account) is a file
/// beside the document and the token is in the Keychain: neither is part of the document the web shares.
extension GymStore {
  private var connectionFile: URL? { dir?.appendingPathComponent("connection.json") }
  private var opLog: OpLog? { dir.map { OpLog(url: $0.appendingPathComponent("ops.json")) } }
  /// The Keychain entry of this folder's connection (a UI test's own folder has its own).
  private var tokenKey: String { (dir?.path ?? "") + "|" + (connection?.server ?? "") }

  func loadConnection() {
    guard let url = connectionFile, let data = try? Data(contentsOf: url) else { return }
    connection = try? JSONDecoder().decode(Connection.self, from: data)
    waiting = opLog?.load().count ?? 0
  }

  private func saveConnection() {
    guard let url = connectionFile else { return }
    if let connection, let data = try? JSONEncoder().encode(connection) { try? data.write(to: url, options: .atomic) }
    else { try? FileManager.default.removeItem(at: url) }
  }

  private var link: ServerLink? {
    guard let c = connection, let base = ServerLink.url(from: c.server), let token = Keychain.read(tokenKey) else { return nil }
    return ServerLink(base: base, token: token)
  }

  /// Every edit the screens make: played onto the document here at once, and (paired) queued for the server, which
  /// gets it played onto its own copy (GymKit Sync). Unpaired, it stays on this phone.
  func apply(_ ops: [JSON]) {
    guard !ops.isEmpty else { return }
    let next = Sync.replay(ops, onto: doc.raw)
    commit(next)
    Catalog.shared.registerCustom(next["customEx"])
    guard connection != nil, !demo else { return }
    for op in ops { queue(op) }
    Task { await syncNow() }
  }

  /// An exercise's picture or clip on the paired server (exercises.js imgSrc / gifSrc: exercise-media/still|clip/).
  func mediaURL(_ kind: String, _ file: JSON?) -> URL? {
    guard let c = connection, let base = ServerLink.url(from: c.server), let f = file?.string, !f.isEmpty else { return nil }
    return base.appendingPathComponent("exercise-media/\(kind)/\(f)")
  }

  /// The profile as the web's "Export backup (JSON)" writes it (the running session left out), in a file to share.
  func backupFile() -> URL? {
    var raw = doc.raw
    raw["active"] = nil
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("mygym-backup-\(Dates.todayISO()).json")
    do { try JSON.object(raw).data().write(to: url, options: .atomic); return url } catch { return nil }
  }

  func queue(_ op: JSON) {
    guard let log = opLog else { return }
    let ops = log.load() + [op]
    try? log.save(ops)
    waiting = ops.count
  }

  /// One sync now (or once more after the one running). Quiet when not paired, in demo mode, or signed out.
  func syncNow() async {
    guard !demo, connection != nil, syncState != .signedOut, var link, let log = opLog else { return }
    if syncing { syncAgain = true; return }
    syncing = true
    defer { syncing = false }
    repeat {
      syncAgain = false
      syncState = .syncing
      do {
        if !renewed {
          if let fresh = try await link.me() { Keychain.write(tokenKey, fresh); link = ServerLink(base: link.base, token: fresh) }
          renewed = true
        }
        let out = try await Sync.run(link, local: doc.raw, ops: log.load())
        // Things went on here while it ran: settle against the document and the log as they are now.
        let (next, remaining) = Sync.settle(out, current: doc.raw, ops: log.load())
        try log.save(remaining)
        waiting = remaining.count
        if out.changed { commit(next); Catalog.shared.registerCustom(next["customEx"]) }
        lastSynced = Date()
        syncState = .idle
      } catch ServerLink.Failure.unauthorized {
        syncState = .signedOut
        return
      } catch is CancellationError {
        syncState = .idle; return      // the app left the foreground mid-sync: whatever was not sent is still queued
      } catch let e as URLError where e.code == .cancelled {
        syncState = .idle; return
      } catch {
        syncState = .offline(Self.describe(error))
        return
      }
    } while syncAgain
  }

  static func describe(_ error: Error) -> String {
    switch error {
    case ServerLink.Failure.server(let code): return "The server answered \(code)."
    case ServerLink.Failure.conflicting: return "The server kept changing. Trying again later."
    case ServerLink.Failure.badReply: return "The server's answer was not readable."
    case let e as URLError where e.code == .notConnectedToInternet: return "No connection."
    case let e as URLError where e.code == .timedOut: return "The server did not answer."
    case let e as URLError where e.code == .cannotFindHost || e.code == .cannotConnectToHost: return "The server cannot be reached."
    default: return error.localizedDescription
    }
  }

  enum PairResult: Equatable { case done, askUpload(Int) }
  enum PairError: Error, Equatable { case badAddress, badCode, unreachable(String) }

  /// Pairs with the code from the web app (Settings → Pair the mobile app) and reads the profile. A phone with
  /// workouts the server does not have is asked about them (`finishPairing`) before anything is uploaded.
  func pair(address: String, code: String) async throws -> PairResult {
    guard let base = ServerLink.url(from: address) else { throw PairError.badAddress }
    let server = base.absoluteString
    let paired: (token: String, name: String)
    do { paired = try await ServerLink.redeem(base: base, code: code) }
    catch ServerLink.Failure.badCode { throw PairError.badCode }
    catch { throw PairError.unreachable(Self.describe(error)) }
    // Pairing again with the server this document came from (a token that expired or was signed out): the
    // document and its queued operations are already that server's, so a normal sync carries on.
    let again = connection?.server == server && doc.raw["_rev"] != nil
    connection = Connection(server: server, account: paired.name)
    Keychain.write(tokenKey, paired.token)
    saveConnection()
    syncState = .idle
    renewed = true
    if again { await syncNow(); return .done }
    let remote: Obj
    do { remote = try await ServerLink(base: base, token: paired.token).pull() }
    catch { throw PairError.unreachable(Self.describe(error)) }
    let here = Sync.onlyHere(local: doc.raw, server: remote)
    if here.isEmpty { adoptFirst(remote, upload: []); return .done }
    pendingUpload = here
    pendingServer = remote
    return .askUpload(here.count)
  }

  /// The answer to "this phone has N workouts the server does not": upload them, or leave them out. Either way
  /// the phone's document as it was is kept in a file beside it (state.before-pairing-<time>.json).
  func finishPairing(upload: Bool) async {
    guard let remote = pendingServer else { return }
    adoptFirst(remote, upload: upload ? pendingUpload ?? [] : [])
    pendingUpload = nil
    pendingServer = nil
    if upload { await syncNow() }
  }

  private func adoptFirst(_ remote: Obj, upload: [JSON]) {
    if let dir, !(doc.raw["workouts"]?.array?.isEmpty ?? true) || !(doc.raw["routines"]?.array?.isEmpty ?? true) {
      let aside = dir.appendingPathComponent("state.before-pairing-\(Int64(Date().timeIntervalSince1970 * 1000)).json")
      try? doc.data().write(to: aside, options: .atomic)
    }
    let ops = Sync.uploadOps(upload)
    try? opLog?.save(ops)
    waiting = ops.count
    let next = Sync.replay(ops, onto: Sync.adopt(server: remote, local: doc.raw))
    commit(next)
    Catalog.shared.registerCustom(next["customEx"])
    lastSynced = Date()
  }

  /// Unpairs this phone: the document stays as it is here, the token goes. Workouts not sent yet stay queued and go
  /// up if this phone is paired with the same server again.
  func disconnect() {
    Keychain.delete(tokenKey)
    connection = nil
    saveConnection()
    syncState = .idle
    lastSynced = nil
  }
}
