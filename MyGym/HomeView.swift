import SwiftUI

/// Today's training and every routine with what it is set to next time. Starting one opens the Workout tab.
struct HomeView: View {
  @Environment(GymStore.self) private var store
  @Binding var tab: AppTab

  var body: some View {
    let today = Today.routineIds(store.S, Dates.todayISO())
    List {
      if store.active != nil {
        Section {
          Button { tab = .workout } label: {
            Label("Resume workout", systemImage: "play.circle.fill").font(.headline)
          }
          .accessibilityIdentifier("resume")
        }
      }
      Section("Today") {
        if today.isEmpty {
          Text("Rest day").foregroundStyle(.secondary)
        } else {
          Button { start(today) } label: {
            Label(Session.deriveSessionName(today.compactMap(routine).map { JS.string($0["name"]) }) ?? "Workout", systemImage: "play.fill")
              .font(.headline)
          }
          .disabled(store.active != nil)
          .accessibilityIdentifier("start-today")
        }
      }
      ForEach(Array(store.routines.enumerated()), id: \.offset) { _, r in
        Section(JS.string(r["name"])) {
          ForEach(Array(JS.arrayOf(r["ex"]).enumerated()), id: \.offset) { k, cfg in
            VStack(alignment: .leading, spacing: 2) {
              Text(Today.exerciseName(cfg["id"]))
              Text(store.nextLine(cfg, routine: r)).font(.subheadline).foregroundStyle(.secondary)
                .accessibilityIdentifier("next-\(JS.string(r["id"]))-\(k)")
            }
          }
          Button("Start \(JS.string(r["name"]))") { start([r["id"] ?? .null]) }
            .disabled(store.active != nil)
            .accessibilityIdentifier("start-\(JS.string(r["id"]))")
        }
      }
    }
    .accessibilityIdentifier("screen.home")
    .navigationTitle("Home")
  }

  private func routine(_ id: JSON) -> JSON? { store.routines.first { $0["id"] == id } }
  private func start(_ ids: [JSON]) { store.start(ids); tab = .workout }
}
