import Testing
@testable import GymKit

@Suite struct LaunchTests {
  @Test func demoModeOnlyWithTheFlagSetToOne() {
    #expect(Launch(environment: ["MYGYM_DEMO": "1"]).demo)
    #expect(!Launch(environment: ["MYGYM_DEMO": "0"]).demo)
    #expect(!Launch(environment: [:]).demo)
  }

  @Test func aTestCanKeepTheDocumentInItsOwnFolder() {
    let l = Launch(environment: ["MYGYM_DATA_DIR": "/tmp/x", "MYGYM_SEED": "demo"])
    #expect(l.dataDir == "/tmp/x" && l.seedDemo && !l.demo)
    #expect(Launch(environment: ["MYGYM_DATA_DIR": ""]).dataDir == nil)
  }

  @Test func threePlaces() {
    #expect(AppTab.allCases.map(\.title) == ["Workout", "History", "Plan", "Exercises", "Settings"])
    #expect(Set(AppTab.allCases.map(\.symbol)).count == AppTab.allCases.count)
  }
}
