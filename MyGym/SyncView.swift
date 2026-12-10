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
  /// Pushed from Settings (its own back button); otherwise a sheet with Done.
  var pushed = false

  var body: some View {
    if pushed { form } else {
      NavigationStack {
        form.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("sync-done") } }
      }
    }
  }

  private var form: some View {
    Form {
      if store.demo {
        Section { Text("Demo mode: this copy of the app never connects to a server.").accessibilityIdentifier("sync-demo") }
      } else if let c = store.connection, store.syncState != .signedOut {
        connected(c)
      } else {
        pairing
      }
      if let issue = store.storageIssue {
        Section { Text(issue).foregroundStyle(.red).accessibilityIdentifier("storage-issue") }
      }
    }
    .navigationTitle("Sync")
    .navigationBarTitleDisplayMode(.inline)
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
      Button("Sync now") { Task { await store.syncNow() } }
        .disabled(store.syncState == .syncing)
        .accessibilityIdentifier("sync-now")
      Button("Disconnect", role: .destructive) { confirmDisconnect = true }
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

/// The connection, always in view in Workout's top-right corner (the web's SyncCloud): quiet while synced, turning
/// while a sync has been out ~300 ms, an arrow while changes wait, crossed out or marked when the server cannot be
/// reached or refuses this phone. A tap explains it: what it means, what is waiting, the last success, and the one
/// thing to do (sync now, try again, pair again). Never in demo mode, without a server, or with "Show connection
/// status" off (the web's setting). It reuses the app's sync loop: nothing here polls.
struct SyncCloudButton: View {
  @Environment(GymStore.self) private var store
  @State private var slow = false
  @State private var waited = false
  @State private var open = false
  @State private var details = false
  static let delay: Duration = .milliseconds(300)

  var body: some View {
    let syncing = store.syncState == .syncing
    let cloud = SyncCloud.of(demo: store.demo, paired: store.connection != nil, shown: store.doc.raw["connStatus"] != .bool(false),
                             state: store.syncState, waiting: store.waiting, lastSynced: store.lastSynced, busy: slow, pendingWaited: waited)
    Group {
      if let cloud {
        // Plain, at a 44-point square: the toolbar's own glass button is a 36-point circle.
        Button { open = true } label: {
          Image(systemName: cloud.symbol)
            .symbolEffect(.rotate, options: .repeat(.continuous), isActive: cloud == .syncing)
            .foregroundStyle(cloud.trouble ? Color.red : Color.primary)
            .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(width: 44, height: 44)
        .accessibilityLabel("Server connection, \(cloud.line)")
        .accessibilityHint("Shows how the sync stands")
        .accessibilityIdentifier("sync-cloud")
        .popover(isPresented: $open, arrowEdge: .top) {
          CloudPanel(cloud: cloud, details: { open = false; details = true }).presentationCompactAdaptation(.popover)
        }
      }
    }
    // The delays: a sync or a waiting change has to last ~300 ms to show, so a quick push does not flicker.
    .task(id: syncing) { slow = false; if syncing { try? await Task.sleep(for: Self.delay); slow = !Task.isCancelled } }
    .task(id: store.waiting > 0) { waited = false; if store.waiting > 0 { try? await Task.sleep(for: Self.delay); waited = !Task.isCancelled } }
    .sheet(isPresented: $details) { SyncView() }
  }
}

private struct CloudPanel: View {
  @Environment(GymStore.self) private var store
  let cloud: SyncCloud
  let details: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(cloud.line, systemImage: cloud.symbol).font(.headline).accessibilityIdentifier("cloud-line")
      if let c = store.connection { Text(c.server).font(.footnote).foregroundStyle(.secondary).lineLimit(1) }
      Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
        GridRow {
          Text("Last synced").foregroundStyle(.secondary)
          Text(store.lastSynced.map { $0.formatted(.relative(presentation: .named)) } ?? "Never").accessibilityIdentifier("cloud-last")
        }
        GridRow {
          Text("Waiting changes").foregroundStyle(.secondary)
          Text("\(store.waiting)").monospacedDigit().accessibilityIdentifier("cloud-waiting")
        }
      }
      .font(.subheadline)
      HStack {
        if cloud == .signedOut {
          Button("Pair again", action: details).buttonStyle(.borderedProminent).accessibilityIdentifier("cloud-action")
        } else {
          Button(cloud.trouble ? "Try again" : "Sync now") { Task { await store.syncNow() } }
            .buttonStyle(.borderedProminent).disabled(store.syncState == .syncing).accessibilityIdentifier("cloud-action")
        }
        Button("Details", action: details).buttonStyle(.bordered).accessibilityIdentifier("cloud-details")
      }
      .controlSize(.large)
    }
    .padding(16)
    .frame(minWidth: 260, alignment: .leading)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("cloud-panel")
  }
}
