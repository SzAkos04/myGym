import SwiftUI

/// Start Workout: an empty workout first, then today's plan with its numbers, then every routine as a template card
/// (its exercises and when it was last done), two to a row where they fit. A running workout is one Resume away.
struct TodayView: View {
  @Environment(GymStore.self) private var store
  @Binding var workoutShown: Bool
  @State private var importing = false
  @State private var showSync = false
  @State private var starting: JSON?
  /// Today's exercises, one by one with their numbers: folded away until "Show exercises".
  @State private var showAll = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var newRoutine: String?
  @State private var opened: String?
  @Environment(\.dynamicTypeSize) private var dynamicType

  var body: some View {
    let iso = Dates.todayISO()
    // What is scheduled today, the cycle's next session when it is today's, or a finished round's next one before its
    // first day (Today.startCard): each named as what it is.
    let card = Today.startCard(store.S, iso)
    let today = card?.ids ?? []
    let todays = today.compactMap(routine)
    let warnings = store.storageIssue != nil || store.syncState == .signedOut || (store.connection != nil && store.waiting > 0 && store.syncState != .signedOut)
    List {
      // Only what needs doing sits above the workout: a save that failed, a sign-out, changes waiting for the server.
      // How the server is doing otherwise ("Synced 2 min ago") is at the bottom.
      if warnings {
        Section {
          if let issue = store.storageIssue {
            Button(issue) { showSync = true }.font(.subheadline).foregroundStyle(.red).frame(minHeight: 44)
              .buttonStyle(.plain).accessibilityIdentifier("storage-banner")
          }
          if store.syncState == .signedOut {
            Button { showSync = true } label: { ServerStatusRow(status: store.serverStatus) }.buttonStyle(.plain).accessibilityIdentifier("server-status")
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
          // A tap opens it, like the bar over the tab bar (RootView); the templates stay below, each preview offering Resume.
          Button { workoutShown = true } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(JS.string(a["name"])).font(.title2.weight(.bold))
              Text("In progress · \(Today.setsLabel(.object(a)))").font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
          }
          .buttonStyle(.plain).accessibilityHint("Opens the workout").accessibilityIdentifier("active-workout")
          .listRowSeparator(.hidden)
        }
      } else if !todays.isEmpty {
        let exercises = todays.flatMap { r in JS.arrayOf(r["ex"]).map { (r, $0) } }
        let sets = exercises.reduce(0) { $0 + RoutineDraft.workingSets($1.1) }
        Section {
          // Today's routine as one unit: when, name, counts, Start, and its exercises opening right under it.
          VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
              Group {
                switch card?.kind {
                case .cycle?: Text("Up next in your cycle · today")
                case .waiting(let d)?: Text("Round done · next round starts \(Self.shortDay(d))")
                default: Text("Today · \(Self.dayLine)")
                }
              }
              .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("today-when")
              Text(Session.deriveSessionName(todays.map { JS.string($0["name"]) }) ?? "Workout").font(.title2.weight(.bold))
                .accessibilityIdentifier("today-name")
              Text("\(Labels.count(exercises.count, "exercise", "exercises")) · \(Labels.count(sets, "set", "sets"))")
                .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("today-summary")
            }
            .accessibilityElement(children: .combine)
            // Before the round's first day it is an early start, which counts for the new round.
            Button(card.map { if case .waiting = $0.kind { return "Start early" }; return "Start" } ?? "Start") { start(today) }
              .buttonStyle(PrimaryButton()).accessibilityIdentifier("start-today")
            // The whole prescription, one tap away, inside the same unit.
            Button { withAnimation(reduceMotion ? nil : .default) { showAll.toggle() } } label: {
              HStack {
                Text(showAll ? "Hide exercises" : "Show exercises").font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: "chevron.down").font(.caption.weight(.semibold)).rotationEffect(.degrees(showAll ? 180 : 0))
              }
              .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showAll ? "Hide exercises" : "Show exercises")
            .accessibilityIdentifier("show-all")
            if showAll {
              VStack(spacing: 0) {
                ForEach(Array(exercises.enumerated()), id: \.offset) { k, pair in
                  if k > 0 { Divider() }
                  HStack(alignment: .firstTextBaseline) {
                    Text(Today.exerciseName(pair.1["id"])).lineLimit(2)
                    Spacer()
                    Text(store.nextLine(pair.1, routine: pair.0))
                      .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                  }
                  .padding(.vertical, 8)
                  // One element per exercise, named for the tests.
                  .accessibilityElement(children: .combine).accessibilityIdentifier("next-\(JS.string(pair.0["id"]))-\(k)")
                }
              }
            }
          }
          .padding(16)
          .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
          .listRowSeparator(.hidden)
          .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
          Button("Start an Empty Workout") { start([]) }.buttonStyle(SecondaryButton()).accessibilityIdentifier("quick-start")
            .listRowSeparator(.hidden)
        }
      } else {
        Section {
          Text(Self.dayLine).font(.subheadline).foregroundStyle(.secondary).listRowSeparator(.hidden)
          Button("Start an Empty Workout") { start([]) }.buttonStyle(PrimaryButton()).accessibilityIdentifier("quick-start")
            .listRowSeparator(.hidden)
        }
        if store.isBlank && store.connection == nil && store.owner == nil && !store.demo {
          Section {
            Text("Nothing here yet.").foregroundStyle(.secondary)
            Button("Connect to your server") { showSync = true }.frame(minHeight: 44).accessibilityIdentifier("connect")
            Button("Import a backup") { importing = true }.frame(minHeight: 44).accessibilityIdentifier("import-backup")
            Button("Try with demo data") { try? store.loadDemo() }.frame(minHeight: 44).accessibilityIdentifier("load-demo")
          } header: { Text("Get started") }
        }
      }

      // A cyclic split: how far this round is, each session a tap to start (in any order), and what is next.
      if Rotation.scheduleModeOf(store.S) == "rotation" {
        Section {
          RoundRow(iso: iso) { id in
            if store.active != nil { workoutShown = true } else { starting = routine(id) }
          }
          .listRowSeparator(.hidden)
        }
      }

      Section {
        if store.routines.isEmpty {
          Text("No templates yet. Make one with + Template.").foregroundStyle(.secondary).accessibilityIdentifier("no-routines")
        } else {
          let columns = dynamicType.isAccessibilitySize ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 12), GridItem(.flexible())]
          LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
            ForEach(Array(store.routines.enumerated()), id: \.offset) { _, r in
              Button { starting = r } label: { TemplateCard(routine: r, last: Stats.lastPerformed(store.S, r["id"] ?? .null)) }
                .buttonStyle(.plain)
                .accessibilityLabel(JS.string(r["name"]))
                .accessibilityHint("Shows the workout before it starts")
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
      if store.serverStatus != .demo && store.syncState != .signedOut && !(store.isBlank && store.connection == nil && store.owner == nil) {
        Section {
          Button { showSync = true } label: { ServerStatusRow(status: store.serverStatus) }
            .buttonStyle(.plain).accessibilityIdentifier("server-status")
        }
      }
    }
    .listStyle(.plain)
    // In a task of its own: SwiftUI cancels the refresh action's task when the view redraws mid-refresh, and the
    // sync redraws the screen at once (it shows "Syncing…"), which cancelled the request it had just sent.
    .refreshable { await Task { await store.syncNow() }.value }
    .sheet(isPresented: $showSync) { SyncView() }
    .accessibilityIdentifier("screen.home")
    .navigationTitle("Start Workout")
    .navigationBarTitleDisplayMode(.inline)   // a compact heading: Start or Resume right under it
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
        SyncCloudButton()
      }
      .sharedBackgroundVisibility(.hidden)
    }
    // A template's preview: what Start builds, nothing started or changed until Start.
    .sheet(isPresented: Binding(get: { starting != nil }, set: { if !$0 { starting = nil } })) {
      if let r = starting {
        TemplatePreview(routine: r,
                        start: { start([r["id"] ?? .null]); starting = nil },
                        resume: { starting = nil; workoutShown = true },
                        edit: { starting = nil; opened = JS.string(r["id"]) })
      }
    }
    .modifier(BackupImport(importing: $importing))
  }

  /// "Thursday 10 December", in English like the rest of the UI (the phone's region would make it "December 9., Wednesday").
  /// "Fri 11 Dec": a round's first day, a pinned session's day.
  static func shortDay(_ iso: String) -> String {
    Dates.noon(iso)?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "en_GB"))) ?? iso
  }
  static var dayLine: String { Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "en_GB"))) }

  private func routine(_ id: JSON) -> JSON? { store.routines.first { $0["id"] == id } }
  private func start(_ ids: [JSON]) { store.start(ids); workoutShown = true }
}

/// A template before it starts: its exercises in the order the workout runs them, each with its warm-ups, working
/// sets and target as Start builds them (Today.routinePreview). Start sits under the list; a running workout is
/// protected (Resume instead). Opening and closing it changes nothing.
private struct TemplatePreview: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let routine: JSON
  let start: () -> Void, resume: () -> Void, edit: () -> Void
  /// One Start per preview: a second tap while the first is opening the workout does nothing.
  @State private var started = false

  var body: some View {
    let items = Today.routinePreview(store.S, routine["id"] ?? .null, unit: store.doc.unit)
    NavigationStack {
      List {
        if items.isEmpty { Text("No exercises yet.").foregroundStyle(.secondary) }
        ForEach(Array(items.enumerated()), id: \.offset) { k, it in
          VStack(alignment: .leading, spacing: 2) {
            Text(it.name).font(.body.weight(.semibold))
            Text(it.line).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
          }
          .frame(minHeight: 44, alignment: .leading)
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier("preview-row-\(k)")
        }
      }
      .listStyle(.plain)
      .navigationTitle(JS.string(routine["name"]))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.accessibilityIdentifier("preview-cancel") }
        ToolbarItem(placement: .primaryAction) { Button("Edit") { edit() }.accessibilityIdentifier("preview-edit") }
      }
      .safeAreaInset(edge: .bottom) {
        VStack(spacing: 6) {
          if let a = store.active {
            Text("\(JS.string(a["name"]).isEmpty ? "A workout" : JS.string(a["name"])) is running. Finish or discard it to start this one.")
              .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Resume workout") { resume() }.buttonStyle(PrimaryButton()).accessibilityIdentifier("preview-resume")
          } else {
            Button("Start Workout") { guard !started else { return }; started = true; start() }
              .buttonStyle(PrimaryButton()).disabled(started).accessibilityIdentifier("confirm-start")
          }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
      }
    }
    .accessibilityIdentifier("template-preview")
  }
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

/// Home's round row (QueueRow.jsx): the round's label and count, one chip per session in order (done ones ticked and
/// inert, the next one lit, a pinned one with its day), and the status line. Any unfinished chip starts that routine.
private struct RoundRow: View {
  @Environment(GymStore.self) private var store
  let iso: String
  let onStart: (JSON) -> Void

  var body: some View {
    if let v = Rotation.queueView(store.S, iso) {
      let managed = Rotation.ownership(store.S) == .managed
      let done = v.items.count - v.remaining.count
      VStack(alignment: .leading, spacing: 8) {
        HStack(alignment: .firstTextBaseline) {
          Text(managed || v.label.isEmpty ? "Rotation" : v.label).font(.subheadline.weight(.semibold))
          Spacer()
          Text(managed ? "\(done) of \(v.items.count) done this round" : "\(done) / \(v.items.count)")
            .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).accessibilityIdentifier("round-count")
        }
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(Array(v.items.enumerated()), id: \.offset) { k, item in
              let word = item.state == "pinned" ? TodayView.shortDay(item.on ?? "") : ["done": "Done", "next": "Up next", "later": "Later"][item.state] ?? ""
              Button { onStart(item.id) } label: {
                HStack(spacing: 4) {
                  if item.state == "done" { Image(systemName: "checkmark").font(.caption.weight(.bold)) }
                  Text(item.name).font(.subheadline.weight(.semibold))
                  // On the lit chip, the accent's own ink (black on dark mode's light orange, white on light mode's dark).
                  Text(word).font(.caption).foregroundStyle(item.state == "next" ? Theme.onAccent : .secondary)
                }
                .padding(.horizontal, 12).frame(minHeight: 36)
                .foregroundStyle(item.state == "next" ? Theme.onAccent : Color.primary)
                .background(item.state == "next" ? Theme.accent : Color(.tertiarySystemFill), in: Capsule())
                .frame(minHeight: 44).contentShape(Rectangle())
              }
              .buttonStyle(.borderless)
              .disabled(item.state == "done")
              .opacity(item.state == "done" ? 0.6 : 1)
              .accessibilityLabel("\(item.name), \(word)")
              .accessibilityIdentifier("round-chip-\(k)")
            }
          }
        }
        Text(status(managed)).font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("round-status")
      }
    } else if !Rotation.queueRecovery(store.S) {
      Text(Rotation.loopIds(store.S).isEmpty ? "No rotation yet. Add routines to it in Plan." : "The loop is not running. Start it in Plan.")
        .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("round-status")
    }
  }

  private func status(_ managed: Bool) -> String {
    switch Rotation.roundStatus(store.S, iso) {
    case .complete?: managed ? "Round complete" : "Week complete, ask the coach"
    case .waiting(let d)?: managed ? "Next round starts \(TodayView.shortDay(d))." : "Next week starts \(TodayView.shortDay(d))"
    case .today(let n)?: "Next: \(n), today"
    case .next(let n)?: "Next: \(n)"
    case .pinned(let n, let d)?: "Next: \(n) · \(TodayView.shortDay(d))"
    case nil: ""
    }
  }
}

/// Import a backup: the file picker, "Replace this phone's data?" over data already here, and why it could not be put
/// in. On the screen that offers it (Settings, Home's Get started), so nothing waits on another screen closing.
struct BackupImport: ViewModifier {
  @Environment(GymStore.self) private var store
  @Binding var importing: Bool
  @State private var importError: String?
  /// A backup picked over data already here: replaced only after "Replace".
  @State private var replacing: Data?

  func body(content: Content) -> some View {
    content
      .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
        guard case .success(let url) = result else { return }
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        // Read once; the store checks it is a backup before anything is asked, and the same bytes go in on Replace.
        let data: Data
        do { data = try Data(contentsOf: url) } catch { importError = "The file could not be read: \(error.localizedDescription)"; return }
        do { try store.importBackup(data) }
        catch GymStore.ProfileError.notEmpty { replacing = data }
        catch GymStore.ProfileError.paired { importError = "This phone syncs with your server: import the backup in the web app instead." }
        catch GymStore.ProfileError.running { importError = "Finish or discard the running workout first." }
        catch { importError = "That file is not a myGym backup. Use Settings → Export backup (JSON) in the web app." }
      }
      .confirmationDialog("Replace this phone's data?", isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }), titleVisibility: .visible) {
        Button("Replace with the backup", role: .destructive) {
          if let d = replacing { do { try store.importBackup(d, replace: true) } catch { importError = "The backup could not be put in: \(error.localizedDescription)" } }
          replacing = nil
        }
      } message: { Text("Every workout and routine on this phone is replaced by the backup's.") }
      .alert("Could not import", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
        Button("OK") { importError = nil }
      } message: { Text(importError ?? "") }
  }
}
