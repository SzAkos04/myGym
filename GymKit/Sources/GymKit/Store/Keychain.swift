import Foundation
import Security

/// Where the paired phone's token is kept. The app's is the Keychain; a test's is a dictionary it can look into.
public protocol TokenStore: Sendable {
  func read(_ account: String) -> String?
  /// false when it could not be stored.
  @discardableResult func write(_ account: String, _ value: String) -> Bool
  func delete(_ account: String)
}

/// The token in the Keychain, readable once the phone has been unlocked after a restart (so a sync in the
/// background works), never in a backup of the app's files.
public struct Keychain: TokenStore {
  static let service = "hu.szakos.mygym.token"
  public init() {}

  public func read(_ account: String) -> String? {
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service,
                            kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
    var out: AnyObject?
    guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  @discardableResult public func write(_ account: String, _ value: String) -> Bool {
    let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service, kSecAttrAccount as String: account]
    let data = Data(value.utf8)
    let updated = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    guard updated == errSecItemNotFound else { return updated == errSecSuccess }
    var add = q
    add[kSecValueData as String] = data
    add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
  }

  public func delete(_ account: String) {
    SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: Self.service, kSecAttrAccount as String: account] as CFDictionary)
  }
}

/// The files the store reads and writes. The app's is the file system; a test's fails where it is told to.
public protocol Disk: Sendable {
  /// nil when there is no such file; throws when there is one that cannot be read.
  func read(_ url: URL) throws -> Data?
  /// Whole and atomic, creating the folder when it is not there yet.
  func write(_ data: Data, to url: URL) throws
  func move(_ from: URL, to: URL) throws
  func remove(_ url: URL) throws
}

public struct LocalDisk: Disk {
  public init() {}
  public func read(_ url: URL) throws -> Data? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    return try Data(contentsOf: url)
  }
  public func write(_ data: Data, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
  }
  public func move(_ from: URL, to: URL) throws { try FileManager.default.moveItem(at: from, to: to) }
  public func remove(_ url: URL) throws {
    guard FileManager.default.fileExists(atPath: url.path) else { return }
    try FileManager.default.removeItem(at: url)
  }
}

/// One HTTP exchange: the request, and the reply's body and status. The app's goes through URLSession; a test's is a
/// fake server that answers when the test lets it.
public typealias HTTPTransport = @Sendable (URLRequest) async throws -> (Data, Int)

public extension URLSession {
  var transport: HTTPTransport {
    { [self] r in
      let (data, resp) = try await self.data(for: r)
      return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }
  }
}
