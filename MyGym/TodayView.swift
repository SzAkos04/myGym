import SwiftUI

/// Start Workout: an empty workout first, then today's plan with its numbers, then every routine as a template card
/// (its exercises and when it was last done), two to a row where they fit. A running workout is one Resume away.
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
  @State private var newRoutine: String?
  @State private var opened: String?
  @Environment(\.dynamicTypeSize) private var dynamicType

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
      } else {
        Section {
          Button("Start an Empty Workout") { start([]) }.buttonStyle(PrimaryButton()).accessibilityIdentifier("quick-start")
            .listRowSeparator(.hidden)
        } header: { Text("Quick Start").font(.headline).foregroundStyle(Color(.label)).textCase(nil) }
      }
      if store.active == nil && !todays.isEmpty {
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
      }

      if store.active == nil {
        Section {
          if store.routines.isEmpty {
            Text("No templates yet. Make one with + Template.").foregroundStyle(.secondary).accessibilityIdentifier("no-routines")
          } else {
            let columns = dynamicType.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible())]
            LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
              ForEach(Array(store.routines.enumerated()), id: \.offset) { _, r in
                Button { starting = r } label: { TemplateCard(routine: r, last: Stats.lastPerformed(store.S, r["id"] ?? .null)) }
                  .buttonStyle(.plain)
                  .accessibilityLabel("Start \(JS.string(r["name"]))")
                  .accessibilityIdentifier("start-\(JS.string(r["id"]))")
                  .contextMenu { Button("Edit template", systemImage: "pencil") { opened = JS.string(r["id"]) } }
              }
            }
            .listRowSeparator(.hidden)
          }
        } header: {
          HStack {
            Text("Templates").font(.title2.weight(.bold)).foregroundStyle(Color(.label))
            Spacer()
            Button { newRoutine = "" } label: { Label("Template", systemImage: "plus").font(.subheadline.weight(.semibold)).labelStyle(TapTarget()) }
              .foregroundStyle(Theme.accent).accessibilityLabel("New template").accessibilityIdentifier("new-template")
          }
          .textCase(nil)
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
    .navigationTitle("Start Workout")
    .navigationDestination(item: $opened) { RoutineEditor(id: $0) }
    .alert("New template", isPresented: Binding(get: { newRoutine != nil }, set: { if !$0 { newRoutine = nil } })) {
      TextField("Name", text: Binding(get: { newRoutine ?? "" }, set: { newRoutine = $0 }))
      Button("Create") {
        let name = (newRoutine ?? "").trimmingCharacters(in: .whitespaces)
        let id = Plan.uid()
        store.apply([Sync.upsertOp("routines", .object(["id": .string(id), "name": .string(name.isEmpty ? "Routine" : name), "ex": .array([])]))])
        opened = id
      }
      Button("Cancel", role: .cancel) {}
    }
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
    } message: { Text("Every workout and routine on this phone is replaced by the backup's.") }
    .alert("Could not import", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
      Button("OK") { importError = nil }
    } message: { Text(importError ?? "") }
  }

  private func routine(_ id: JSON) -> JSON? { store.routines.first { $0["id"] == id } }
  private func start(_ ids: [JSON]) { store.start(ids); workoutShown = true }
}

/// A routine as a card: its name, the first exercises, and the day it was last done.
private struct TemplateCard: View {
  let routine: JSON
  let last: String?
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(JS.string(routine["name"])).font(.headline).foregroundStyle(.primary).lineLimit(2)
      let names = JS.arrayOf(routine["ex"]).map { Today.exerciseName($0["id"]) }
      Text(names.isEmpty ? "No exercises yet" : names.joined(separator: ", ")).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
      Spacer(minLength: 0)
      if let last, let d = Dates.noon(last) {
        Label(d.formatted(.dateTime.year().month(.abbreviated).day()), systemImage: "clock")
          .font(.footnote).foregroundStyle(.secondary)
      }
    }
    .frame(maxWidth: .infinity, minHeight: 116, alignment: .topLeading)
    .padding(12)
    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator), lineWidth: 0.5))
    .contentShape(RoundedRectangle(cornerRadius: 12))
  }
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
