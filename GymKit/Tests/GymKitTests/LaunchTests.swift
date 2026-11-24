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

  @Test func theTabsAreTheWebAppsInItsOrder() {
    // The web's tab bar (frontend/src/components/TabBar.jsx): Home, Plan, Start, Stats, Exercises.
    #expect(AppTab.allCases.map(\.title) == ["Home", "Plan", "Workout", "Stats", "Exercises"])
    #expect(Set(AppTab.allCases.map(\.symbol)).count == AppTab.allCases.count)
  }
}
