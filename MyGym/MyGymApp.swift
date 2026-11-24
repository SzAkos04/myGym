import SwiftUI

@main
struct MyGymApp: App {
  private let launch = Launch(environment: ProcessInfo.processInfo.environment)

  var body: some Scene {
    WindowGroup {
      RootView(demo: launch.demo)
        .tint(Theme.accent)
    }
  }
}

enum Theme {
  /// The web app's orange (--acc, frontend/src/index.css), darker in light mode and lighter in dark mode so a
  /// selected tab's small label passes 4.5:1 on the tab bar's own grey (the web's #ff6a3d does not, either mode).
  static let accent = Color(UIColor { $0.userInterfaceStyle == .dark
    ? UIColor(red: 1, green: 0x8a / 255, blue: 0x5c / 255, alpha: 1)
    : UIColor(red: 0xa8 / 255, green: 0x36 / 255, blue: 0x0a / 255, alpha: 1) })
}

struct RootView: View {
  let demo: Bool
  @State private var tab: AppTab = .home

  var body: some View {
    TabView(selection: $tab) {
      ForEach(AppTab.allCases, id: \.self) { t in
        Tab(t.title, systemImage: t.symbol, value: t) {
          NavigationStack { screen(t) }
        }
      }
    }
  }

  @ViewBuilder private func screen(_ t: AppTab) -> some View {
    // ponytail: placeholders until each screen's milestone (docs/PLAN.md) replaces it.
    // (Not ContentUnavailableView: its grey calendar glyph fails the contrast audit.)
    Text(demo ? "Demo data" : "Not built yet")
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityIdentifier("screen.\(t.rawValue)")
      .navigationTitle(t.title)
  }
}
