import SwiftUI

/// Today: what is planned, with the numbers it is set to, and one Start. Then the last workout and the other routines.
struct TodayView: View {
  @Environment(GymStore.self) private var store
  @Binding var workoutShown: Bool
  @State private var importing = false
  @State private var importError: String?
  /// A backup picked over data already here: replaced only after "Replace".
  @State private var replacing: Data?
  @State private var showSync = false
  @State private var showSettings = false
  @State private var starting: JSON?
  /// How many of today's exercises the list shows before "Show all".
  @State private var showAll = false

  var body: some View {
    let iso = Dates.todayISO()
    let today = Today.routineIds(store.S, iso)
    let todays = today.compactMap(routine)
    List {
      Section {
        VStack(alignment: .leading, spacing: 4) {
          // English, like the rest of the UI (the phone's region would make it "December 9., Wednesday")
          Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "en_GB"))))
            .font(.subheadline).foregroundStyle(.secondary)
          if store.serverStatus != .demo && !(store.isBlank && store.connection == nil && store.owner == nil) {
            Button { showSync = true } label: { ServerStatusRow(status: store.serverStatus) }
              .buttonStyle(.plain).accessibilityIdentifier("server-status")
          }
          if let issue = store.storageIssue {
            Button(issue) { showSync = true }.font(.subheadline).foregroundStyle(.red).frame(minHeight: 44)
              .buttonStyle(.plain).accessibilityIdentifier("storage-banner")
          }
          if store.connection != nil && store.syncState != .signedOut && store.waiting > 0 {
            Button(Labels.waitingBanner(store.waiting)) { showSync = true }.font(.subheadline).frame(minHeight: 44)
              .buttonStyle(.plain).accessibilityIdentifier("sync-banner")
          }
        }
        .listRowSeparator(.hidden)
      }

      if let a = store.active {
        Section {
          Text(JS.string(a["name"])).font(.title.weight(.bold))
          Text("In progress · \(Today.setsLabel(.object(a)))").foregroundStyle(.secondary).monospacedDigit()
          Button("Resume") { workoutShown = true }.buttonStyle(PrimaryButton()).accessibilityIdentifier("resume")
            .listRowSeparator(.hidden)
        }
      } else if !todays.isEmpty {
        let exercises = todays.flatMap { r in JS.arrayOf(r["ex"]).map { (r, $0) } }
        Section {
          Text(Session.deriveSessionName(todays.map { JS.string($0["name"]) }) ?? "Workout").font(.title.weight(.bold))
            .listRowSeparator(.hidden, edges: .top)
          ForEach(Array(exercises.prefix(showAll ? exercises.count : 8).enumerated()), id: \.offset) { k, pair in
            HStack(alignment: .firstTextBaseline) {
              Text(Today.exerciseName(pair.1["id"])).lineLimit(1)
              Spacer()
              Text(store.nextLine(pair.1, routine: pair.0))
                .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
                .accessibilityIdentifier("next-\(JS.string(pair.0["id"]))-\(k)")
            }
          }
          if exercises.count > 8 && !showAll {
            Button("Show all \(exercises.count)") { showAll = true }.frame(minHeight: 44).accessibilityIdentifier("show-all")
          }
          Button("Start") { start(today) }.buttonStyle(PrimaryButton()).accessibilityIdentifier("start-today")
            .listRowSeparator(.hidden)
        }
      } else if store.isBlank && store.connection == nil && store.owner == nil && !store.demo {
        Section {
          Text("Nothing here yet.").foregroundStyle(.secondary)
          Button("Connect to your server") { showSync = true }.frame(minHeight: 44).accessibilityIdentifier("connect")
          Button("Import a backup") { importing = true }.frame(minHeight: 44).accessibilityIdentifier("import-backup")
          Button("Try with demo data") { try? store.loadDemo() }.frame(minHeight: 44).accessibilityIdentifier("load-demo")
        } header: { Text("Get started") }
      } else if store.routines.isEmpty {
        Section { Text("No routines yet. Make one in Plan.").foregroundStyle(.secondary).accessibilityIdentifier("no-routines") }
      } else {
        Section { Text("Rest day.").foregroundStyle(.secondary) }
      }

      if let last = Today.lastSession(store.S, iso) {
        Section("Last workout") {
          VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
              Text(last.name)
              Spacer()
              Text(last.daysAgo == 0 ? "today" : last.daysAgo == 1 ? "yesterday" : "\(last.daysAgo) days ago").foregroundStyle(.secondary)
            }
            Text([last.mins > 0 ? "\(last.mins) min" : nil, Stats.volumeText(last.volume, unit: store.doc.unit),
                  last.records > 0 ? "\(last.records) \(last.records == 1 ? "record" : "records")" : nil].compactMap { $0 }.joined(separator: " · "))
              .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
          }
          .frame(minHeight: 44)
        }
      }

      let others = store.routines.filter { r in !today.contains(r["id"] ?? .null) }
      if !others.isEmpty && store.active == nil {
        Section(todays.isEmpty ? "Routines" : "Other routines") {
          ForEach(Array(others.enumerated()), id: \.offset) { _, r in
            Button { starting = r } label: {
              HStack {
                Text(JS.string(r["name"])).foregroundStyle(.primary)
                Spacer()
                Text("\(JS.arrayOf(r["ex"]).count) exercises").font(.subheadline).foregroundStyle(.secondary)
              }
              .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Start \(JS.string(r["name"]))")
            .accessibilityIdentifier("start-\(JS.string(r["id"]))")
          }
        }
      }
    }
    .listStyle(.plain)
    // In a task of its own: SwiftUI cancels the refresh action's task when the view redraws mid-refresh, and the
    // sync redraws the screen at once (it shows "Syncing…"), which cancelled the request it had just sent.
    .refreshable { await Task { await store.syncNow() }.value }
    .sheet(isPresented: $showSync) { SyncView() }
    .sheet(isPresented: $showSettings) { SettingsView(importBackup: { showSettings = false; importing = true }) }
    .accessibilityIdentifier("screen.home")
    .navigationTitle("Today")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button("Settings") { showSettings = true }.accessibilityIdentifier("menu-settings")
      }
    }
    .confirmationDialog(starting.map { "Start \(JS.string($0["name"]))?" } ?? "", isPresented: Binding(get: { starting != nil }, set: { if !$0 { starting = nil } }), titleVisibility: .visible) {
      Button("Start") { if let r = starting { start([r["id"] ?? .null]) }; starting = nil }.accessibilityIdentifier("confirm-start")
    }
    .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
      guard case .success(let url) = result else { return }
      let ok = url.startAccessingSecurityScopedResource()
      defer { if ok { url.stopAccessingSecurityScopedResource() } }
      do { try store.importBackup(Data(contentsOf: url)) }
      catch GymStore.ProfileError.notEmpty { replacing = try? Data(contentsOf: url) }
      catch GymStore.ProfileError.paired { importError = "This phone syncs with your server: import the backup in the web app instead." }
      catch GymStore.ProfileError.running { importError = "Finish or discard the running workout first." }
      catch { importError = "That file is not a myGym backup. Use Settings → Export backup (JSON) in the web app." }
    }
    .confirmationDialog("Replace this phone's data?", isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }), titleVisibility: .visible) {
      Button("Replace with the backup", role: .destructive) {
        if let d = replacing { do { try store.importBackup(d, replace: true) } catch { importError = "That file is not a myGym backup." } }
        replacing = nil
      }
    } message: { Text("Every workout, routine and weigh-in on this phone is replaced by the backup's.") }
    .alert("Could not import", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
      Button("OK") { importError = nil }
    } message: { Text(importError ?? "") }
  }

  private func routine(_ id: JSON) -> JSON? { store.routines.first { $0["id"] == id } }
  private func start(_ ids: [JSON]) { store.start(ids); workoutShown = true }
}

/// "Synced 2 min ago", "Syncing…", "Offline: …", "Signed out", "Not connected to a server": one line of words, in red
/// only when something needs doing.
struct ServerStatusRow: View {
  let status: GymStore.ServerStatus
  var body: some View {
    let (text, color): (String, Color) = switch status {
    case .connected(let t?): ("Synced \(t.formatted(.relative(presentation: .named)))", .secondary)
    case .connected(nil): ("Connected", .secondary)
    case .syncing: ("Syncing…", .secondary)
    case .offline(let why): ("Offline: \(why)", .secondary)
    case .signedOut: ("Signed out of the server: pair again", .red)
    case .notPaired, .demo: ("Not connected to a server", .secondary)
    }
    Text(text).font(.subheadline).foregroundStyle(color)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
  }
}
