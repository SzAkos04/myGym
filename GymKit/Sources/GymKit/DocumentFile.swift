import Foundation

/// The document on the phone, one JSON file. Written whole and atomically (a crash leaves the old file or the
/// new one, never half of one); a file that cannot be read is moved aside as `<name>.unreadable-<ms>.json`
/// rather than written over, since it may be the only copy of what was logged offline.
public struct DocumentFile: Sendable {
  public let url: URL
  public init(url: URL) { self.url = url }

  public func load() throws -> GymDocument {
    guard let data = try? Data(contentsOf: url) else { return GymDocument() }
    if let doc = try? GymDocument(data: data) { return doc }
    let stem = url.deletingPathExtension().lastPathComponent
    let aside = url.deletingLastPathComponent()
      .appendingPathComponent("\(stem).unreadable-\(Int64(Date().timeIntervalSince1970 * 1000)).json")
    try FileManager.default.moveItem(at: url, to: aside)
    return GymDocument()
  }

  public func save(_ doc: GymDocument) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try doc.data().write(to: url, options: .atomic)
  }
}
