/// How the app was started: `MYGYM_DEMO=1` (the UI tests, screenshots) runs on fake data with no
/// server and no saved state touched.
public struct Launch: Sendable {
  public let demo: Bool
  /// UI tests only: where the document is kept (a fresh folder per test), and whether to start it from the demo profile.
  public let dataDir: String?
  public let seedDemo: Bool
  /// UI tests only: `MYGYM_SEED=history` starts from the demo's workouts with no routines (a profile with a past and no plan).
  public let seedHistoryOnly: Bool
  public init(environment: [String: String]) {
    demo = environment["MYGYM_DEMO"] == "1"
    dataDir = environment["MYGYM_DATA_DIR"].flatMap { $0.isEmpty ? nil : $0 }
    seedDemo = environment["MYGYM_SEED"] == "demo" || environment["MYGYM_SEED"] == "history"
    seedHistoryOnly = environment["MYGYM_SEED"] == "history"
  }
}

/// The tab bar: five places, Workout first (selected on launch), then History, Plan, Exercises and Settings. A running
/// workout is a page over them, not a tab. The exercise library is its own tab (its own stack); pickers reuse it.
public enum AppTab: String, CaseIterable, Sendable {
  case today, log, plan, exercises, settings

  public var title: String {
    switch self {
    case .today: "Workout"
    case .log: "History"
    case .plan: "Plan"
    case .exercises: "Exercises"
    case .settings: "Settings"
    }
  }

  /// SF Symbol name.
  public var symbol: String {
    switch self {
    case .today: "plus.circle"
    case .log: "clock"
    case .plan: "calendar"
    case .exercises: "dumbbell"
    case .settings: "gearshape"
    }
  }
}
