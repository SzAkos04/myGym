import SwiftUI

@main
struct MyGymApp: App {
  @State private var store = GymStore(launch: Launch(environment: ProcessInfo.processInfo.environment))
  @Environment(\.scenePhase) private var phase

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(store)
        .tint(Theme.accent)
    }
    .onChange(of: phase) { _, now in if now == .background { store.flush() } }
  }
}

enum Theme {
  /// The web app's orange (--acc, frontend/src/index.css), darker in light mode and lighter in dark mode so a
  /// selected tab's small label passes 4.5:1 on the tab bar's own grey (the web's #ff6a3d does not, either mode).
  static let accent = Color(UIColor { $0.userInterfaceStyle == .dark
    ? UIColor(red: 1, green: 0x8a / 255, blue: 0x5c / 255, alpha: 1)
    : UIColor(red: 0xa8 / 255, green: 0x36 / 255, blue: 0x0a / 255, alpha: 1) })
  /// Text on the accent: black on the light orange of dark mode, white on the dark orange of light mode (the web's --on-acc).
  static let onAccent = Color(UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
}

struct RootView: View {
  @Environment(GymStore.self) private var store
  @Environment(\.scenePhase) private var phase
  @State private var tab: AppTab = .home

  var body: some View {
    TabView(selection: $tab) {
      ForEach(AppTab.allCases, id: \.self) { t in
        Tab(t.title, systemImage: t.symbol, value: t) {
          NavigationStack { screen(t) }
        }
      }
    }
    .onAppear { if store.active != nil { tab = .workout } }
    // While the app is open: a sync now and every minute after (the web asks every half minute); a return to the
    // foreground starts it again at once.
    .task(id: phase) {
      while phase == .active && !Task.isCancelled {
        await store.syncNow()
        try? await Task.sleep(for: .seconds(60))
      }
    }
  }

  @ViewBuilder private func screen(_ t: AppTab) -> some View {
    switch t {
    case .home: HomeView(tab: $tab)
    case .workout: WorkoutView(tab: $tab)
    default:
      // ponytail: placeholders until each screen's milestone (docs/PLAN.md) replaces it.
      Text(store.demo ? "Demo data" : "Not built yet")
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("screen.\(t.rawValue)")
        .navigationTitle(t.title)
    }
  }
}
