import CryptoKit
import Foundation
import Testing
@testable import GymKit

/// A custom exercise's picture (customEx.media, uploaded from the web): fetched once from the server with the phone's
/// token, kept on the phone, and only ever the file its hash names.
@MainActor @Suite struct MediaTests {
  static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

  @Test func aPictureComesFromTheServerOnceThenFromThePhone() async throws {
    let w = World()
    let png = Data("picture".utf8), h = Self.hash(png)
    w.server.media = [h: png]
    let s = try await w.paired(ScriptedServer.A)
    #expect(await s.uploadedMedia(h) == png)
    w.server.down = true
    #expect(await s.uploadedMedia(h) == png, "from the phone's copy, offline")
    #expect(w.server.log.filter { $0.contains("/api/media/") }.count == 1)
  }

  @Test func aFileThatIsNotWhatItsHashSaysIsRefused() async throws {
    let w = World()
    let h = Self.hash(Data("real".utf8))
    w.server.media = [h: Data("spoilt".utf8)]
    let s = try await w.paired(ScriptedServer.A)
    #expect(await s.uploadedMedia(h) == nil)
    #expect(await s.uploadedMedia("../state") == nil)
    #expect(await s.uploadedMedia(Self.hash(Data("missing".utf8))) == nil)
  }

  @Test func anExercisesPictureAndPosterAreItsMediaHashes() {
    let ex: JSON = .object(["id": .string("x"), "media": .object(["kind": .string("image"), "hash": .string("aa"), "poster": .object(["hash": .string("bb")])])])
    #expect(Library.pictureHash(ex) == "aa")
    #expect(Library.pictureHash(ex, poster: true) == "bb")
    #expect(Library.pictureHash(.object(["id": .string("y"), "media": .object(["kind": .string("image"), "hash": .string("cc")])]), poster: true) == "cc")
    #expect(Library.pictureHash(.object(["id": .string("z")])) == nil)
  }
}
