/// How the app was started: `MYGYM_DEMO=1` (the UI tests, screenshots) runs on fake data with no
/// server and no saved state touched.
public struct Launch: Sendable {
  public let demo: Bool
  public init(environment: [String: String]) { demo = environment["MYGYM_DEMO"] == "1" }
}

/// The tab bar, in the web app's order (frontend/src/components/TabBar.jsx). Settings lives under
/// Home there and here.
public enum AppTab: String, CaseIterable, Sendable {
  case home, plan, workout, stats, exercises

  public var title: String {
    switch self {
    case .home: "Home"
    case .plan: "Plan"
    case .workout: "Workout"
    case .stats: "Stats"
    case .exercises: "Exercises"
    }
  }

  /// SF Symbol name.
  public var symbol: String {
    switch self {
    case .home: "house"
    case .plan: "calendar"
    case .workout: "play.circle.fill"
    case .stats: "chart.xyaxis.line"
    case .exercises: "dumbbell"
    }
  }
}
