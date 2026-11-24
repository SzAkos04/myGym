import Foundation

/// The profile's state document, the one the web app keeps (frontend/src/store/useStore.js `S`) and the server
/// stores (`GET/PUT /api/data`). Held raw: the typed reads below are views onto it, and nothing this app does not
/// own is ever rebuilt from them, so a field the web adds tomorrow survives a round trip through the phone.
public struct GymDocument: Equatable, Sendable {
  public var raw: [String: JSON]

  public init(raw: [String: JSON] = [:]) { self.raw = raw }

  public init(data: Data) throws {
    guard case .object(let o) = try JSON(data: data) else { throw DocumentError.notAnObject }
    raw = o
  }

  public func data() -> Data { JSON.object(raw).data() }

  // Typed reads, with the web's DEF where the profile never set the value.
  public var unit: String { raw["unit"]?.string ?? "kg" }
  public var restSec: Double { raw["restSec"]?.number ?? 90 }
  public var workouts: [JSON] { raw["workouts"]?.array ?? [] }
  public var routines: [JSON] { raw["routines"]?.array ?? [] }
  public var bodyweight: [JSON] { raw["bodyweight"]?.array ?? [] }
  /// The confirmed working weight per exercise: `{ w, d }` (the web's S.exWeights).
  public var exWeights: [String: Double] { (raw["exWeights"]?.object ?? [:]).compactMapValues { $0["w"]?.number } }
}

public enum DocumentError: Error { case notAnObject }

/// A backup from the web (Settings → Export backup (JSON), lib/backup-media.js): the state document itself.
public enum Backup {
  public enum Failure: Error, Equatable { case notABackup }

  /// The document a backup file holds; refused unless it has the web's `workouts` and `routines` lists.
  /// A session that was running on the device that exported it is left behind: it belongs to that device.
  public static func read(_ data: Data) throws -> GymDocument {
    guard var doc = try? GymDocument(data: data), doc.raw["workouts"]?.array != nil, doc.raw["routines"]?.array != nil else {
      throw Failure.notABackup
    }
    doc.raw["active"] = nil
    return doc
  }
}
