import SwiftUI

/// Connecting this phone to the myGym server, and how the sync stands once it is.
struct SyncView: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var address = ""
  @State private var code = ""
  @State private var busy = false
  @State private var error: String?
  @State private var confirmDisconnect = false

  var body: some View {
    NavigationStack {
      Form {
        if store.demo {
          Section { Text("Demo mode: this copy of the app never connects to a server.").accessibilityIdentifier("sync-demo") }
        } else if let c = store.connection, store.syncState != .signedOut {
          connected(c)
        } else {
          pairing
        }
        if let issue = store.storageIssue {
          Section { Label(issue, systemImage: "exclamationmark.triangle").foregroundStyle(.red).accessibilityIdentifier("storage-issue") }
        }
      }
      .navigationTitle("Sync")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("sync-done") } }
      .onAppear { if address.isEmpty { address = store.connection?.server ?? "" } }
      // The question is the store's (a first pairing waiting for its answer): closing this screen and opening it
      // again asks it again, and nothing is replaced until it is answered.
      .alert("This phone has \(Labels.count(store.pendingUpload?.count ?? 0, "workout", "workouts")) the server does not",
             isPresented: Binding(get: { !(store.pendingUpload ?? []).isEmpty }, set: { _ in })) {
        Button("Upload them") { Task { await store.finishPairing(upload: true) } }
        Button("Leave them out", role: .destructive) { Task { await store.finishPairing(upload: false) } }
      } message: {
        Text("Upload them to your profile, or use only what the server has (this phone's copy is kept in a file). Demo data or a backup you imported here: leave them out.")
      }
      .confirmationDialog("Disconnect this phone?", isPresented: $confirmDisconnect, titleVisibility: .visible) {
        Button("Disconnect", role: .destructive) { store.disconnect() }
      } message: {
        Text(store.waiting > 0 ? "\(Labels.count(store.waiting, "change", "changes")) \(store.waiting == 1 ? "is" : "are") not on the server yet. They stay on this phone and go up when you pair it with the same account again." : "Your data stays on this phone.")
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
    if let error = error ?? store.pairingIssue { Section { Text(error).foregroundStyle(.red).accessibilityIdentifier("pair-error") } }
    Section {
      Button {
        busy = true
        error = nil
        Task {
          defer { busy = false }
          do {
            _ = try await store.pair(address: address, code: code)
            code = ""
          } catch GymStore.PairError.badAddress { error = "That is not a server address." }
          catch GymStore.PairError.storage { error = "The phone could not save the connection. Make some space and try again." }
          catch GymStore.PairError.demo { error = "Demo mode never connects." }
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
        LabeledContent("Waiting", value: Labels.count(store.waiting, "change", "changes")).accessibilityIdentifier("sync-waiting")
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
