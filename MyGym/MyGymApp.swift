import SwiftUI
import UserNotifications

@main
struct MyGymApp: App {
  @State private var store = GymStore(launch: Launch(environment: ProcessInfo.processInfo.environment))
  @Environment(\.scenePhase) private var phase

  var body: some Scene {
    WindowGroup {
      RootView()
        .environment(store)
        // Ink, not orange, for links, toolbar words and switches: the accent is kept for each screen's one button.
        .tint(.primary)
    }
    .onChange(of: phase) { _, now in if now == .background { store.flush() } }
  }
}

enum Theme {
  /// The web app's orange (--acc, frontend/src/index.css), darker in light mode and lighter in dark mode so small text
  /// in it passes 4.5:1 on the system backgrounds. Used for one thing per screen: the action that matters there.
  static let accent = Color(UIColor { $0.userInterfaceStyle == .dark
    ? UIColor(red: 1, green: 0x8a / 255, blue: 0x5c / 255, alpha: 1)
    : UIColor(red: 0xa8 / 255, green: 0x36 / 255, blue: 0x0a / 255, alpha: 1) })
  /// Finish: green, dark enough for white text in light mode, bright with black text in dark mode.
  static let go = Color(UIColor { $0.userInterfaceStyle == .dark
    ? UIColor(red: 0x30 / 255, green: 0xd1 / 255, blue: 0x58 / 255, alpha: 1)
    : UIColor(red: 0x1b / 255, green: 0x6e / 255, blue: 0x2e / 255, alpha: 1) })
  static let onGo = Color(UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
  /// Text on the accent: black on the light orange of dark mode, white on the dark orange of light mode (the web's --on-acc).
  static let onAccent = Color(UIColor { $0.userInterfaceStyle == .dark ? .black : .white })
}

/// The one filled button of a screen: full width, the accent, a word on it.
struct PrimaryButton: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .font(.headline)
      .frame(maxWidth: .infinity, minHeight: 50)
      .foregroundStyle(Theme.onAccent)
      .background(Theme.accent.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 12))
  }
}

struct RootView: View {
  @Environment(GymStore.self) private var store
  @Environment(\.scenePhase) private var phase
  @State private var tab: AppTab = .today
  /// The running workout is a page over the tabs: opened by Start, hidden with "Hide", back with "Resume".
  @State private var workoutShown = false

  var body: some View {
    TabView(selection: $tab) {
      ForEach(AppTab.allCases, id: \.self) { t in
        Tab(t.title, systemImage: t.symbol, value: t) {
          NavigationStack { screen(t) }
        }
      }
    }
    .fullScreenCover(isPresented: $workoutShown) {
      NavigationStack { WorkoutView(shown: $workoutShown) }.environment(store).tint(.primary)
    }
    .onAppear { if store.active != nil { workoutShown = true } }
    // The screen stays on while a workout runs (the profile's keepAwake, on unless switched off on the web).
    .onChange(of: store.active != nil, initial: true) { _, running in
      UIApplication.shared.isIdleTimerDisabled = running && store.doc.raw["keepAwake"] != .bool(false)
    }
    // Not in demo mode: the permission prompt would stop the UI tests.
    .onChange(of: store.rest) { _, r in if !store.demo { RestAlert.schedule(r) } }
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
    case .today: TodayView(workoutShown: $workoutShown)
    case .log: LogView()
    case .plan: PlanView()
    }
  }
}

/// "Rest over" on the lock screen: a local notification at the rest's end, replaced whenever the rest changes. iOS
/// shows it only when the app is not in front (in front, the panel counts down).
enum RestAlert {
  static let id = "rest-over"
  static func schedule(_ rest: GymStore.Rest?) {
    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [id])
    guard let rest, rest.ends > .now else { return }
    center.requestAuthorization(options: [.alert, .sound]) { ok, _ in
      guard ok else { return }
      let c = UNMutableNotificationContent()
      c.title = "Rest over"
      c.body = "Next set."
      c.sound = .default
      c.interruptionLevel = .timeSensitive
      let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, rest.ends.timeIntervalSinceNow), repeats: false)
      center.add(UNNotificationRequest(identifier: id, content: c, trigger: trigger))
    }
  }
}
