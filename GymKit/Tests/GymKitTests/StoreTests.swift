import Foundation
import Testing
@testable import GymKit

@Suite struct StoreTests {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("gymkit-\(UUID().uuidString)")
  var file: URL { dir.appendingPathComponent("state.json") }

  @Test func nothingSavedYetIsAnEmptyDocument() throws {
    #expect(try DocumentFile(url: file).load() == GymDocument())
  }

  @Test func savedAndLoadedIsTheSameDocument() throws {
    let doc = try GymDocument(data: DocumentTests.fixture("demo-state"))
    let f = DocumentFile(url: file)
    try f.save(doc)
    #expect(try f.load() == doc)
    #expect(try DocumentTests.sameJSON(Data(contentsOf: file), DocumentTests.fixture("demo-state")))
  }

  /// A file this app cannot read is the user's data all the same: it is moved aside, never written over.
  @Test func anUnreadableFileIsMovedAsideNotWrittenOver() throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try Data("{\"workouts\":[".utf8).write(to: file)
    let f = DocumentFile(url: file)
    #expect(try f.load() == GymDocument())
    let aside = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix("state.unreadable-") }
    #expect(aside.count == 1)
    #expect(try String(contentsOf: dir.appendingPathComponent(aside[0]), encoding: .utf8) == "{\"workouts\":[")
    #expect(!FileManager.default.fileExists(atPath: file.path))
  }
}
