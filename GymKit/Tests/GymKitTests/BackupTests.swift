import Foundation
import Testing
@testable import GymKit

@Suite struct BackupTests {
  @Test func theWebsBackupIsTheDocumentItself() throws {
    let data = try DocumentTests.fixture("demo-state")
    let doc = try Backup.read(data)
    #expect(doc.routines.count == (try GymDocument(data: data)).routines.count)
    #expect(!doc.workouts.isEmpty)
  }

  @Test func anythingElseIsRefused() {
    for text in ["{}", "[]", "{\"workouts\": []}", "{\"workouts\": {}, \"routines\": []}", "not json", "{\"hello\": 1}"] {
      #expect(throws: Backup.Failure.notABackup) { try Backup.read(Data(text.utf8)) }
    }
  }

  @Test func aSessionRunningOnTheExportingDeviceStaysThere() throws {
    let doc = try Backup.read(Data(#"{"workouts":[],"routines":[],"active":{"id":"a"},"unit":"lb"}"#.utf8))
    #expect(doc.raw["active"] == nil)
    #expect(doc.unit == "lb")
  }
}
