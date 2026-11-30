import Charts
import SwiftUI

/// Today's training and every routine with what it is set to next time. Starting one opens the Workout tab.
struct HomeView: View {
  @Environment(GymStore.self) private var store
  @Binding var tab: AppTab
  @State private var importing = false
  @State private var importError: String?
  /// A backup picked from the menu over data already here: replaced only after "Replace".
  @State private var replacing: Data?
  @State private var showSync = false
  @State private var showSettings = false

  var body: some View {
    let iso = Dates.todayISO()
    let today = Today.routineIds(store.S, iso)
    let week = Today.week(store.S, iso)
    ScrollView {
      VStack(alignment: .leading, spacing: 14) {
        VStack(alignment: .leading, spacing: 2) {
          // English, like the rest of the UI (the phone's region would make it "November 24., Tuesday")
          Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "en_GB"))))
            .font(.subheadline).foregroundStyle(.secondary)
          Text(Today.greeting(hour: Calendar.current.component(.hour, from: Date()))).font(.title2.weight(.bold))
        }
        // Only when the sync needs a look: signed out, or workouts that have not reached the server.
        if let issue = store.storageIssue {
          Button { showSync = true } label: { Label(issue, systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundStyle(.red) }
            .accessibilityIdentifier("storage-banner")
        }
        // Whether this phone reaches the server, always in sight once there is a server (or data without one).
        if store.serverStatus != .demo && !(store.isBlank && store.connection == nil && store.owner == nil) {
          Button { showSync = true } label: { ServerStatusRow(status: store.serverStatus) }
            .accessibilityIdentifier("server-status")
        }
        if store.connection != nil && store.syncState != .signedOut && store.waiting > 0 {
          Button { showSync = true } label: { Label(Labels.waitingBanner(store.waiting), systemImage: "icloud.and.arrow.up").font(.subheadline) }
            .accessibilityIdentifier("sync-banner")
        }
        if store.active != nil {
          Hero(caption: "In progress", title: JS.string(store.active?["name"]), action: "Resume workout", symbol: "play.fill") { tab = .workout }
            .accessibilityIdentifier("resume")
        } else if !today.isEmpty {
          let rs = today.compactMap(routine)
          Hero(caption: "Today · \(rs.reduce(0) { $0 + JS.arrayOf($1["ex"]).count }) exercises",
               title: Session.deriveSessionName(rs.map { JS.string($0["name"]) }) ?? "Workout",
               action: "Start workout", symbol: "play.fill") { start(today) }
            .accessibilityIdentifier("start-today")
        } else if !store.routines.isEmpty {
          Card {
            Text("Rest day").font(.title3.weight(.semibold))
            Text("Nothing planned today. Any routine below still starts a workout.").font(.subheadline).foregroundStyle(.secondary)
          }
        }
        // The start card replaces nothing: only on a phone with nothing on it and no account (a profile with history
        // and no routines, a running workout or a paired phone gets a card that only points to the Plan tab).
        if store.isBlank && store.connection == nil && store.owner == nil && !store.demo {
          Card {
            Text("Get started").font(.title3.weight(.semibold))
            Text("Nothing here yet. Connect to your server, bring your data over from the web app (Settings → Export backup (JSON)), or try the app with example data.")
              .font(.subheadline).foregroundStyle(.secondary)
            Button { showSync = true } label: { Label("Connect to your server", systemImage: "link").frame(minHeight: 44) }
              .accessibilityIdentifier("connect")
            Button { importing = true } label: { Label("Import a backup", systemImage: "square.and.arrow.down").frame(minHeight: 44) }
              .accessibilityIdentifier("import-backup")
            Button { try? store.loadDemo() } label: { Label("Try with demo data", systemImage: "sparkles").frame(minHeight: 44) }
              .accessibilityIdentifier("load-demo")
          }
        } else if store.routines.isEmpty {
          Card {
            Text("No routines yet").font(.title3.weight(.semibold))
            Text("Make one on the Plan tab.").font(.subheadline).foregroundStyle(.secondary)
          }
          .accessibilityIdentifier("no-routines")
        }
        if !store.routines.isEmpty || !store.doc.workouts.isEmpty {
          let up = Today.goesUp(store.S, today)
          if !up.isEmpty { GoesUpCard(items: up) }
          WeekCard(days: Today.weekDays(store.S, iso), done: week.done, planned: week.planned, streak: Today.streakWeeks(store.S, iso))
          if let last = Today.lastSession(store.S, iso) { LastCard(last: last, records: Today.recentRecords(store.S, limit: 3), unit: store.doc.unit) }
          ProgressSection(lifts: Today.liftTrends(store.S, iso, weeks: 8, limit: 4), bodyweight: Today.bodyweightTrend(store.S, iso, weeks: 4),
                          month: Today.monthDays(store.S, iso), unit: store.doc.unit)
        }
        ForEach(Array(store.routines.enumerated()), id: \.offset) { _, r in
          Card {
            HStack {
              Text(JS.string(r["name"])).font(.title3.weight(.semibold))
              Spacer()
              Button("Start") { start([r["id"] ?? .null]) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).fontWeight(.semibold)
                .disabled(store.active != nil)
                .accessibilityLabel("Start \(JS.string(r["name"]))")
                .accessibilityIdentifier("start-\(JS.string(r["id"]))")
            }
            ForEach(Array(JS.arrayOf(r["ex"]).enumerated()), id: \.offset) { k, cfg in
              VStack(alignment: .leading, spacing: 2) {
                Text(Today.exerciseName(cfg["id"]))
                Text(store.nextLine(cfg, routine: r)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                  .accessibilityIdentifier("next-\(JS.string(r["id"]))-\(k)")
              }
              .padding(.top, 4)
            }
          }
        }
      }
      .padding()
    }
    // In a task of its own: SwiftUI cancels the refresh action's task when the view redraws mid-refresh, and the
    // sync redraws Home at once (it shows "Syncing…"), which cancelled the request it had just sent.
    .refreshable { await Task { await store.syncNow() }.value }
    .sheet(isPresented: $showSync) { SyncView() }
    .sheet(isPresented: $showSettings) { SettingsView() }
    .background(Color(.systemGroupedBackground))
    .accessibilityIdentifier("screen.home")
    .navigationTitle("Home")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button { showSettings = true } label: { Label("Settings", systemImage: "gearshape") }
            .accessibilityIdentifier("menu-settings")
          Button { showSync = true } label: { Label(store.connection == nil ? "Connect to your server" : "Sync", systemImage: "arrow.triangle.2.circlepath") }
            .accessibilityIdentifier("menu-sync")
          // A backup replaces the profile: only for a phone that is not connected (the server's copy wins there).
          if store.connection == nil && store.owner == nil && !store.demo {
            Button { importing = true } label: { Label("Import a backup", systemImage: "square.and.arrow.down") }
              .disabled(store.active != nil)
              .accessibilityIdentifier("menu-import")
          }
        } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("More") }
        .accessibilityIdentifier("home-menu")
      }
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
  private func start(_ ids: [JSON]) { store.start(ids); tab = .workout }
}

/// The orange card at the top of Home: today's session (or the one running), one tap to start it.
private struct Hero: View {
  let caption: String, title: String, action: String, symbol: String
  let tap: () -> Void

  var body: some View {
    Button(action: tap) {
      VStack(alignment: .leading, spacing: 6) {
        Text(caption).font(.subheadline)
        Text(title).font(.title2.weight(.bold)).lineLimit(2)
        Label(action, systemImage: symbol).font(.headline).padding(.top, 6)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(18)
      .foregroundStyle(Theme.onAccent)
      .background(alignment: .trailing) {
        Image(systemName: "dumbbell.fill").font(.system(size: 96)).rotationEffect(.degrees(-30))
          .foregroundStyle(Theme.onAccent.opacity(0.14)).offset(x: 18).accessibilityHidden(true)
      }
      .background(Theme.accent, in: RoundedRectangle(cornerRadius: 20))
      .clipShape(RoundedRectangle(cornerRadius: 20))
    }
    .buttonStyle(.plain)
  }
}

/// This week at a glance: a dot per day (filled when trained, ringed today, outlined when planned), the count
/// against the plan and the streak of training weeks.
private struct WeekCard: View {
  let days: [Today.Day]
  let done: Int, planned: Int, streak: Int

  var body: some View {
    Card {
      HStack(alignment: .firstTextBaseline) {
        Text("This week").font(.headline)
        Text(planned > 0 ? "\(done)/\(planned)" : "\(done)").font(.headline.monospacedDigit()).foregroundStyle(.secondary)
        Spacer()
        if streak > 0 {
          Label("\(streak) \(streak == 1 ? "week" : "weeks")", systemImage: "flame.fill")
            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            .symbolEffect(.bounce, options: .nonRepeating, value: streak)
        }
      }
      HStack(spacing: 0) {
        ForEach(days, id: \.iso) { d in
          VStack(spacing: 6) {
            ZStack {
              Circle().fill(d.trained ? Theme.accent : Color.clear)
              Circle().strokeBorder(d.today ? Theme.accent : Color(.tertiaryLabel), lineWidth: d.today ? 2.5 : (d.planned && !d.trained ? 1.5 : 0))
              if d.trained { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Theme.onAccent) }
            }
            .frame(width: 30, height: 30)
            Text(d.letter).font(.caption.weight(d.today ? .bold : .regular)).foregroundStyle(d.today ? .primary : .secondary)
          }
          .frame(maxWidth: .infinity)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Trained on \(days.filter(\.trained).count) of 7 days")
    }
  }
}

/// The weights that go up in today's session, each with how much: the first thing worth knowing today.
private struct GoesUpCard: View {
  let items: [Today.Up]

  var body: some View {
    Card {
      Label("Goes up today", systemImage: "arrow.up.right").font(.headline).foregroundStyle(Theme.accent)
      ForEach(items, id: \.id) { u in
        HStack {
          Text(Today.exerciseName(.string(u.id))).lineLimit(1)
          Spacer()
          Text(u.text).font(.subheadline.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(Theme.accent).background(Theme.accent.opacity(0.15), in: Capsule())
        }
      }
    }
  }
}

/// The last session in a line, and the records set lately as chips.
private struct LastCard: View {
  let last: Today.Last
  let records: [Today.Record]
  let unit: String

  var body: some View {
    Card {
      HStack(alignment: .firstTextBaseline) {
        Text("Last time").font(.headline)
        Spacer()
        Text(last.daysAgo == 0 ? "today" : last.daysAgo == 1 ? "yesterday" : "\(last.daysAgo) days ago").font(.subheadline).foregroundStyle(.secondary)
      }
      Text([last.name, last.mins > 0 ? "\(last.mins) min" : nil, Stats.volumeText(last.volume, unit: unit)].compactMap { $0 }.joined(separator: " · "))
        .monospacedDigit()
      if !records.isEmpty {
        Text(records.count == 1 ? "Latest record" : "Latest records").font(.subheadline).foregroundStyle(.secondary).padding(.top, 2)
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 6) {
            ForEach(records, id: \.id) { r in
              Label("\(Today.exerciseName(.string(r.id))) \(Today.num(r.weight)) \(unit)", systemImage: "trophy.fill")
                .font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .foregroundStyle(Theme.accent).background(Theme.accent.opacity(0.15), in: Capsule())
            }
          }
        }
      }
    }
  }
}

/// The lifts trained most lately with their estimated 1RM line, the bodyweight trend, and the month's training days.
private struct ProgressSection: View {
  let lifts: [Today.Trend]
  let bodyweight: Today.Trend?
  let month: (offset: Int, days: [Today.Day])
  let unit: String

  var body: some View {
    let tiles = lifts.map { ($0, Today.exerciseName(.string($0.id)), "est. 1RM", "8 wk") } + (bodyweight.map { [($0, "Bodyweight", "", "4 wk")] } ?? [])
    if !tiles.isEmpty {
      LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
        ForEach(tiles, id: \.1) { t, name, what, span in TrendTile(trend: t, name: name, what: what, span: span, unit: unit) }
      }
    }
    let tally = Today.monthTally(month.days)
    Card {
      HStack {
        Text(month.days.first.flatMap { Dates.noon($0.iso) }?.formatted(.dateTime.month(.wide).locale(Locale(identifier: "en_GB"))) ?? "").font(.headline)
        Spacer()
        Text(tally.text).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).accessibilityIdentifier("month-tally")
      }
      LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
        ForEach(0..<month.offset, id: \.self) { _ in Color.clear.frame(height: 22) }
        ForEach(month.days, id: \.iso) { d in
          RoundedRectangle(cornerRadius: 5)
            .fill(d.trained ? Theme.accent : Color(.tertiarySystemFill))
            .overlay { if d.today { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary, lineWidth: 1.5) } }
            .frame(height: 22)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(tally.accessibility)
    }
  }
}

/// A number, its change over the span (orange when it went up), and its line.
private struct TrendTile: View {
  let trend: Today.Trend
  let name: String, what: String, span: String, unit: String

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(name).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
      Text("\(Today.num(trend.now)) \(unit)").font(.title3.weight(.bold).monospacedDigit())
      Text("\(trend.delta >= 0 ? "+" : "")\(Today.num(trend.delta)) in \(span)").font(.caption.weight(.semibold).monospacedDigit())
        .foregroundStyle(trend.delta > 0 && what != "" ? Theme.accent : Color.secondary)
      Chart(Array(trend.points.enumerated()), id: \.offset) { i, y in
        LineMark(x: .value("Session", i), y: .value(what, y)).interpolationMethod(.catmullRom)
          .foregroundStyle(trend.delta > 0 && what != "" ? Theme.accent : Color.secondary)
      }
      .chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: .automatic(includesZero: false))
      .frame(height: 30).accessibilityHidden(true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    .accessibilityElement(children: .combine)
  }
}

/// A rounded tile on the grouped background, the screens' one container.
struct Card<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    VStack(alignment: .leading, spacing: 8) { content }
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
      .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
  }
}

/// "Connected · synced 2 min ago", "Syncing…", "Offline: …", "Signed out", "Not connected to a server".
struct ServerStatusRow: View {
  let status: GymStore.ServerStatus
  var body: some View {
    let (text, symbol, color): (String, String, Color) = switch status {
    case .connected(let t?): ("Connected · synced \(t.formatted(.relative(presentation: .named)))", "checkmark.icloud", .green)
    case .connected(nil): ("Connected", "checkmark.icloud", .green)
    case .syncing: ("Syncing…", "arrow.triangle.2.circlepath.icloud", .secondary)
    case .offline(let why): ("Offline: \(why)", "icloud.slash", .orange)
    case .signedOut: ("Signed out of the server: pair again", "person.crop.circle.badge.exclamationmark", .red)
    case .notPaired, .demo: ("Not connected to a server", "icloud.slash", .secondary)
    }
    Label { Text(text).foregroundStyle(.primary) } icon: { Image(systemName: symbol).foregroundStyle(color) }
      .font(.subheadline)
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .contentShape(Rectangle())
  }
}
