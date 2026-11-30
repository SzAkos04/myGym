import Foundation

/// The document on the phone, one JSON file. Written whole and atomically (a crash leaves the old file or the
/// new one, never half of one); a file that cannot be parsed is moved aside as `<name>.unreadable-<ms>.json`
/// rather than written over, since it may be the only copy of what was logged offline. A file that is there and
/// cannot be read at all (a read error, not a parse error) throws: the caller must not write over it either.
public struct DocumentFile: Sendable {
  public let url: URL
  let disk: Disk
  public init(url: URL, disk: Disk = LocalDisk()) { self.url = url; self.disk = disk }

  public func load() throws -> GymDocument { try loadReporting().doc }

  /// The document, and the name it was moved aside under when it could not be parsed.
  public func loadReporting() throws -> (doc: GymDocument, setAside: String?) {
    guard let data = try disk.read(url) else { return (GymDocument(), nil) }
    if let doc = try? GymDocument(data: data) { return (doc, nil) }
    let stem = url.deletingPathExtension().lastPathComponent
    let name = "\(stem).unreadable-\(Int64(Date().timeIntervalSince1970 * 1000)).json"
    try disk.move(url, to: url.deletingLastPathComponent().appendingPathComponent(name))
    return (GymDocument(), name)
  }

  public func save(_ doc: GymDocument) throws { try disk.write(doc.data(), to: url) }
}
