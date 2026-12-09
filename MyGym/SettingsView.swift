import SwiftUI

/// Settings: the workout's rest, where planned sessions start from, sync, a backup, and which build this is.
struct SettingsView: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var showSync = false
  /// Import a backup (Today runs the file picker): only on a phone with no server, where the backup is the profile.
  var importBackup: (() -> Void)? = nil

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
            HStack { Text(store.connection == nil ? "Connect to your server" : "Sync"); Spacer(); if store.connection != nil { SyncStatusText().foregroundStyle(.secondary) } }
              .frame(minHeight: 44)
          }
          .accessibilityIdentifier("settings-sync")
          if let importBackup, store.connection == nil && store.owner == nil && !store.demo {
            Button("Import a backup") { importBackup() }.frame(minHeight: 44).disabled(store.active != nil)
              .accessibilityIdentifier("menu-import")
          }
          if let file = store.backupFile() {
            ShareLink(item: file) { Text("Export backup (JSON)").frame(minHeight: 44) }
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
