import Foundation

/// The cloud in Workout's top-right corner (the web's SyncCloud.jsx / sync-cloud.js): how this phone's connection
/// stands, drawn from the store's real state. Nil when there is nothing to watch: demo mode, no server, or
/// "Show connection status" switched off on the web (connStatus false).
public enum SyncCloud: Sendable, Equatable {
  /// Synced, with the time of the last success.
  case ok(Date)
  /// Paired, but no sync has succeeded yet: not the same as synced.
  case never
  /// A sync has been out for a moment (`busy`, delayed ~300 ms by the view so a quick push does not flicker).
  case syncing
  /// Changes waiting past their grace (`pendingWaited`).
  case waiting(Int)
  /// The server cannot be reached.
  case offline(String)
  /// The server refuses this phone (signed out).
  case signedOut

  static func of(demo: Bool, paired: Bool, shown: Bool, state: GymStore.SyncState, waiting: Int, lastSynced: Date?,
                        busy: Bool, pendingWaited: Bool) -> SyncCloud? {
    guard !demo, paired, shown else { return nil }
    switch state {
    case .signedOut: return .signedOut
    case .offline(let why): return .offline(why)
    case .syncing: return busy ? .syncing : lastSynced.map(SyncCloud.ok) ?? .never
    case .idle:
      if waiting > 0 && pendingWaited { return .waiting(waiting) }
      return lastSynced.map(SyncCloud.ok) ?? .never
    }
  }

  /// The headline: "All synced", "Not synced yet", "Syncing…", "3 changes waiting", the offline reason, "Signed out".
  public var line: String {
    switch self {
    case .ok: "All synced"
    case .never: "Not synced yet"
    case .syncing: "Syncing…"
    case .waiting(let n): "\(Labels.count(n, "change", "changes")) waiting"
    case .offline(let why): why.isEmpty ? "Can't reach the server" : why
    case .signedOut: "Signed out: pair again"
    }
  }
  /// SF Symbol: the shape says the state as well as the colour does.
  public var symbol: String {
    switch self {
    case .ok: "checkmark.icloud"
    case .never: "icloud"
    case .syncing: "arrow.triangle.2.circlepath.icloud"
    case .waiting: "icloud.and.arrow.up"
    case .offline: "icloud.slash"
    case .signedOut: "exclamationmark.icloud"
    }
  }
  /// Trouble: the panel's action is a reconnect, not a sync.
  public var trouble: Bool { switch self { case .offline, .signedOut: true; default: false } }
}

