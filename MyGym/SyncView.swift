import SwiftUI

/// Connecting this phone to the myGym server, and how the sync stands once it is.
struct SyncView: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var address = ""
  @State private var code = ""
  @State private var busy = false
  @State private var error: String?
  @State private var ask: Int?
  @State private var confirmDisconnect = false

  var body: some View {
    NavigationStack {
      Form {
        if let c = store.connection, store.syncState != .signedOut {
          connected(c)
        } else {
          pairing
        }
      }
      .navigationTitle("Sync")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("sync-done") } }
      .onAppear { if address.isEmpty { address = store.connection?.server ?? "" } }
      .alert("This phone has \(ask ?? 0) \(ask == 1 ? "workout" : "workouts") the server does not", isPresented: Binding(get: { ask != nil }, set: { if !$0 { ask = nil } })) {
        Button("Upload them") { Task { await store.finishPairing(upload: true); ask = nil } }
        Button("Leave them out", role: .destructive) { Task { await store.finishPairing(upload: false); ask = nil } }
      } message: {
        Text("Upload them to your profile, or use only what the server has (this phone's copy is kept in a file). Demo data or a backup you imported here: leave them out.")
      }
      .confirmationDialog("Disconnect this phone?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
        Button("Disconnect", role: .destructive) { store.disconnect() }
      } message: {
        Text(store.waiting > 0 ? "\(store.waiting) \(store.waiting == 1 ? "workout is" : "workouts are") not on the server yet. They stay on this phone." : "Your data stays on this phone.")
      }
    }
  }

  @ViewBuilder private var pairing: some View {
    Section {
      TextField("Server address", text: $address)
        .textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        .accessibilityIdentifier("pair-address")
      TextField("Pairing code", text: $code)
        .textInputAutocapitalization(.characters).autocorrectionDisabled()
        .font(.body.monospaced())
        .accessibilityIdentifier("pair-code")
    } header: {
      Text(store.syncState == .signedOut ? "Signed out: pair again" : "Connect to your server")
    } footer: {
      Text("On the web app: Settings → Pair the mobile app. The code works for five minutes. The address is the one you open the web app at, e.g. myserver.example:8081.")
    }
    if let error { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("pair-error") } }
    Section {
      Button {
        busy = true
        error = nil
        Task {
          defer { busy = false }
          do {
            switch try await store.pair(address: address, code: code) {
            case .done: code = ""
            case .askUpload(let n): code = ""; ask = n
            }
          } catch GymStore.PairError.badAddress { error = "That is not a server address." }
          catch GymStore.PairError.badCode { error = "That code is not valid any more. Make a new one on the web app." }
          catch GymStore.PairError.unreachable(let why) { error = why }
          catch { self.error = error.localizedDescription }
        }
      } label: {
        HStack { Text("Connect").fontWeight(.semibold); if busy { Spacer(); ProgressView() } }
      }
      .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty || code.trimmingCharacters(in: .whitespaces).isEmpty)
      .accessibilityIdentifier("pair-connect")
    }
  }

  @ViewBuilder private func connected(_ c: GymStore.Connection) -> some View {
    Section {
      LabeledContent("Server", value: c.server)
      LabeledContent("Profile", value: c.account)
      LabeledContent("Status") { SyncStatusText().accessibilityIdentifier("sync-status") }
      if store.waiting > 0 {
        LabeledContent("Waiting", value: "\(store.waiting) \(store.waiting == 1 ? "workout" : "workouts")").accessibilityIdentifier("sync-waiting")
      }
    }
    Section {
      Button { Task { await store.syncNow() } } label: { Label("Sync now", systemImage: "arrow.triangle.2.circlepath") }
        .disabled(store.syncState == .syncing)
        .accessibilityIdentifier("sync-now")
      Button(role: .destructive) { confirmDisconnect = true } label: { Label("Disconnect", systemImage: "link.badge.plus") }
        .accessibilityIdentifier("sync-disconnect")
    }
  }
}

/// "Synced 2 min ago", "Syncing…", "Offline: …", "Signed out".
struct SyncStatusText: View {
  @Environment(GymStore.self) private var store
  var body: some View {
    switch store.syncState {
    case .syncing: Text("Syncing…")
    case .signedOut: Text("Signed out").foregroundStyle(.red)
    case .offline(let why): Text(why).foregroundStyle(.secondary)
    case .idle:
      if let t = store.lastSynced { Text("Synced \(t.formatted(.relative(presentation: .named)))") } else { Text("Not synced yet") }
    }
  }
}
