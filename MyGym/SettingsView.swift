import SwiftUI

/// Settings: the workout's rest, where planned sessions start from, sync, a backup, and which build this is.
struct SettingsView: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var showSync = false

  var body: some View {
    NavigationStack {
      Form {
        Section("Workout") {
          HStack {
            Text("Rest between sets")
            Spacer()
            NumberField(value: store.restSec, unit: "seconds", step: 15, id: "rest-default") { v in
              store.apply([Sync.setOp("restSec", .num(Swift.min(900, Swift.max(0, v ?? 0))))])
            }
            .frame(width: 150)
          }
          Toggle("Rest timer after each set", isOn: Binding(get: { store.autoRest }, set: { store.autoRest = $0 }))
            .frame(minHeight: 44).accessibilityIdentifier("settings-autorest")
          Picker("Planned sessions start from", selection: Binding(
            get: { store.doc.raw["startFrom"] == .string("last") ? "last" : "plan" },
            set: { store.apply([Sync.setOp("startFrom", .string($0))]) })) {
            Text("The plan's reps").tag("plan"); Text("Last time's reps").tag("last")
          }
          .frame(minHeight: 44)
        }
        Section {
          LabeledContent("Weight unit", value: store.doc.unit)
        } footer: { Text("Switching units converts every logged weight; do it in the web app (Settings → General).") }
        Section("Data") {
          Button { showSync = true } label: {
            HStack { Label(store.connection == nil ? "Connect to your server" : "Sync", systemImage: "arrow.triangle.2.circlepath"); Spacer(); if store.connection != nil { SyncStatusText().foregroundStyle(.secondary) } }
              .frame(minHeight: 44)
          }
          .accessibilityIdentifier("settings-sync")
          if let file = store.backupFile() {
            ShareLink(item: file) { Label("Export backup (JSON)", systemImage: "square.and.arrow.up").frame(minHeight: 44) }
              .accessibilityIdentifier("settings-export")
          }
        }
        Section("About") {
          LabeledContent("Version", value: "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"))")
          LabeledContent("Workouts", value: "\(store.doc.workouts.count)")
          LabeledContent("Routines", value: "\(store.routines.count)")
        }
      }
      .navigationTitle("Settings")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("settings-done") } }
      .sheet(isPresented: $showSync) { SyncView() }
    }
    .accessibilityIdentifier("screen.settings")
  }
}
