import Charts
import SwiftUI

/// History: every completed workout as a card, newest first by when it happened, under its month; each exercise's
/// progress one tap away, and the calendar in the toolbar.
struct LogView: View {
  @Environment(GymStore.self) private var store
  @State private var calendar = false

  var body: some View {
    let ws = store.doc.workouts.sorted { History.workoutAt($0) > History.workoutAt($1) }
    let months = Dictionary(grouping: ws) { String((History.workoutDay($0) ?? "").prefix(7)) }
    List {
      Section {
        NavigationLink { ProgressList() } label: { Text("Progress by exercise").frame(minHeight: 44) }
          .accessibilityIdentifier("open-progress")
      }
      if ws.isEmpty { Text("No workouts yet.").foregroundStyle(.secondary) }
      ForEach(months.keys.sorted(by: >), id: \.self) { m in
        Section {
          ForEach(months[m]!, id: \.self) { w in WorkoutCardLink(w: w) }
        } header: { Text(Self.month(m).uppercased()).font(.footnote.weight(.semibold)) }
      }
    }
    .listStyle(.plain)
    .accessibilityIdentifier("screen.history")
    .navigationTitle("History")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        // The primary ink (white in dark mode, near-black in light), like every other toolbar word.
        Button("Calendar") { calendar = true }.foregroundStyle(Color.primary).accessibilityIdentifier("open-calendar")
      }
    }
    .sheet(isPresented: $calendar) { CalendarSheet().environment(store) }
  }

  static func day(_ iso: String) -> String {
    Dates.noon(iso).map { $0.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "en_GB"))) } ?? iso
  }
  static func month(_ ym: String) -> String {
    Dates.noon(ym + "-01").map { $0.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "en_GB"))) } ?? ym
  }
}

/// A workout card that opens the workout.
private struct WorkoutCardLink: View {
  let w: JSON
  var body: some View {
    NavigationLink { WorkoutDetail(key: Sync.workoutKey(w)) } label: { WorkoutCard(w: w) }
      .accessibilityIdentifier("workout-\(Sync.workoutKey(w))")
      .listRowSeparator(.hidden)
      .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
  }
}

/// Its name and day; how long, the volume, the records; then each exercise with the working sets done and the best
/// set of that workout (not last time's: that is the live workout's Previous).
struct WorkoutCard: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dynamicTypeSize) private var dynamicType
  let w: JSON
  var body: some View {
    let mins = History.durationMins(w)
    let prs = JS.arrayOf(w["prs"]).count
    let lines = Stats.cardLines(w, S: store.S, locale: .current)
    VStack(alignment: .leading, spacing: 6) {
      Text(JS.string(w["name"]).isEmpty ? "Workout" : JS.string(w["name"])).font(.headline)
      if let d = History.workoutDay(w).flatMap(Dates.noon) {
        Text(d.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).font(.subheadline).foregroundStyle(.secondary)
      }
      HStack(spacing: 16) {
        if mins > 0 { Label("\(mins)m", systemImage: "clock.fill") }
        if JS.number(w["vol"]) > 0 { Label(Stats.volumeText(JS.number(w["vol"]), unit: store.doc.unit, locale: .current), systemImage: "scalemass.fill") }
      }
      .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
      // Records stand out: the trophy and the count in the accent (4.5:1 as text in both themes), never grey.
      if prs > 0 { RecordsBadge(count: prs) }
      if !lines.isEmpty {
        if dynamicType.isAccessibilitySize {
          // At the largest sizes each exercise takes the width, its best set under it.
          VStack(alignment: .leading, spacing: 8) {
            ForEach(lines, id: \.id) { l in
              VStack(alignment: .leading, spacing: 0) {
                Text("\(l.sets) × \(Today.exerciseName(l.id))")
                Text("Best: \(l.best ?? "—")").monospacedDigit()
              }
              .font(.subheadline).foregroundStyle(.secondary)
              .accessibilityElement(children: .combine)
            }
          }
          .padding(.top, 4)
        } else {
          // Best Set as wide as its longest value (never cut); the exercise names take the rest, on two lines if
          // needed, so names that start alike stay told apart.
          Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
            GridRow {
              Text("Exercise").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
              Text("Best Set").font(.subheadline.weight(.semibold))
            }
            ForEach(lines, id: \.id) { l in
              GridRow(alignment: .firstTextBaseline) {
                Text("\(l.sets) × \(Today.exerciseName(l.id))").lineLimit(2).fixedSize(horizontal: false, vertical: true)
                  .frame(maxWidth: .infinity, alignment: .leading)
                Text(l.best ?? "—").monospacedDigit().lineLimit(1).fixedSize()
                  .accessibilityIdentifier("best-\(JS.string(l.id))")
              }
              .font(.subheadline).foregroundStyle(.secondary)
              .accessibilityElement(children: .combine)
            }
          }
          .padding(.top, 4)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(14)
    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator), lineWidth: 1))
  }
}

/// The months since the first workout, scrolled to this one, with the days trained marked. A marked day opens its
/// workouts (both, when there were two). Weeks start on the profile's week start; days are the phone's local days.
private struct CalendarSheet: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var picked: String?

  var body: some View {
    let today = Dates.todayISO()
    let months = Stats.months(store.S, through: today)
    let first = Dates.weekStartOf(store.S)
    let letters = (0..<7).map { ["S", "M", "T", "W", "T", "F", "S"][($0 + first) % 7] }
    NavigationStack {
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(alignment: .leading, spacing: 24) {
            ForEach(months, id: \.self) { m in
              let grid = Today.monthDays(store.S, m + "-01")
              VStack(alignment: .leading, spacing: 8) {
                Text(LogView.month(m)).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                  ForEach(0..<grid.offset, id: \.self) { k in Color.clear.frame(height: 1).id("\(m)-pad-\(k)") }
                  ForEach(grid.days, id: \.iso) { d in day(d) }
                }
              }
              .id(m)
            }
          }
          .padding()
        }
        .safeAreaInset(edge: .top, spacing: 0) {
          HStack(spacing: 4) { ForEach(Array(letters.enumerated()), id: \.offset) { _, l in Text(l).frame(maxWidth: .infinity) } }
            .font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.horizontal).padding(.vertical, 6)
            .background(.bar).accessibilityHidden(true)
        }
        .onAppear { proxy.scrollTo(months.last, anchor: .bottom) }
        .accessibilityIdentifier("screen.calendar")
      }
      .navigationTitle("Calendar")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close").accessibilityIdentifier("calendar-close")
        }
      }
      .navigationDestination(item: $picked) { iso in DayWorkouts(iso: iso) { dismiss() } }
    }
  }

  @ViewBuilder private func day(_ d: Today.Day) -> some View {
    let label = Text(d.letter).font(.body.monospacedDigit().weight(d.trained ? .semibold : .regular))
      .frame(width: 40, height: 40)
    if d.trained {
      Button { picked = d.iso } label: {
        label.foregroundStyle(Theme.onGo)
          .background(Circle().fill(Theme.go))
          .frame(maxWidth: .infinity, minHeight: 44)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("\(LogView.day(d.iso)), trained")
      .accessibilityIdentifier("day-\(d.iso)")
    } else {
      label.foregroundStyle(d.iso == Dates.todayISO() ? Theme.accent : .primary)   // monthDays marks the day it was given (the 1st).frame(maxWidth: .infinity, minHeight: 44)
        .accessibilityLabel(LogView.day(d.iso))
    }
  }
}

/// The workouts of one calendar day, newest first (in the calendar's sheet, so ✕ closes it from here too).
private struct DayWorkouts: View {
  @Environment(GymStore.self) private var store
  let iso: String
  let dismissSheet: () -> Void
  var body: some View {
    List { ForEach(Stats.workoutsOn(store.S, iso), id: \.self) { WorkoutCardLink(w: $0) } }
      .listStyle(.plain)
      .navigationTitle(LogView.day(iso))
      .navigationBarTitleDisplayMode(.inline)
      .accessibilityIdentifier("screen.day")
      .toolbar {
        ToolbarItem(placement: .topBarTrailing) {
          Button { dismissSheet() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close").accessibilityIdentifier("calendar-close")
        }
      }
  }
}

/// The exercises you train most, each with its best estimated 1RM and its last sessions' line.
private struct ProgressList: View {
  @Environment(GymStore.self) private var store
  var body: some View {
    let top = Stats.topExercises(store.S, limit: 60)
    List {
      if top.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
      ForEach(top, id: \.self) { id in
        NavigationLink { ExerciseDetail(id: id) } label: { StrengthRow(id: id) }
      }
    }
    .listStyle(.plain)
    .navigationTitle("Progress")
    .navigationBarTitleDisplayMode(.inline)
  }
}

/// An exercise with its best estimated 1RM and how the last sessions went.
private struct StrengthRow: View {
  @Environment(GymStore.self) private var store
  let id: JSON
  var body: some View {
    let h = Library.history(store.S, id)
    let pts = h.prefix(12).reversed().compactMap(\.est)
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(Today.exerciseName(id))
        if let best = h.compactMap(\.est).max() {
          Text("est. 1RM \(Labels.num(.num(best), locale: .current)) \(store.doc.unit)").font(.subheadline).foregroundStyle(.secondary)
        }
      }
      Spacer()
      if pts.count >= 2 {
        Chart(Array(pts.enumerated()), id: \.offset) { p in
          LineMark(x: .value("n", p.offset), y: .value("1RM", p.element)).foregroundStyle(.primary)
        }
        .chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: .automatic(includesZero: false))
        .frame(width: 90, height: 36).accessibilityHidden(true)
      }
    }
    .frame(minHeight: 44)
  }
}

/// One saved workout: every exercise with its sets as the web writes them; it can be deleted (not from Saved).
struct WorkoutDetail: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let key: String
  var canDelete = true
  @State private var confirmDelete = false

  var body: some View {
    let w = store.doc.workouts.first { Sync.workoutKey($0) == key }
    List {
      if let w {
        Section {
          if let day = History.workoutDay(w) { LabeledContent("Day", value: LogView.day(day)) }
          LabeledContent("Session", value: Today.sessionLine(w))
          if JS.truthy(w["note"]) { Text(JS.string(w["note"])) }
        }
        // What this workout set a record in, first: each exercise with the load that set it.
        if !JS.arrayOf(w["prs"]).isEmpty {
          Section { EarnedRecords(w: w) } header: { RecordsBadge(count: JS.arrayOf(w["prs"]).count).textCase(nil) }
        }
        ForEach(Array(JS.arrayOf(w["entries"]).enumerated()), id: \.offset) { _, e in
          Section {
            let cfg: JSON = { var c = JS.objectOf(e["target"]); c["id"] = e["id"]; return .object(c) }()
            let sets = JS.arrayOf(e["sets"])
            ForEach(Array(sets.enumerated()), id: \.offset) { k, s in
              // Numbered as the live workout numbers them: warm-ups W, work sets from 1, a timed L/R pair one set.
              let n = WorkoutModel.setNumber(sets, k)
              HStack {
                Text(n.hasPrefix("W") ? "W" : n).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
                  .accessibilityLabel(n.hasPrefix("W") ? "Warm-up \(n.dropFirst())" : "Set \(n)")
                  .accessibilityIdentifier("detail-set-\(k)")
                // The recorded numbers as logged (102.25 stays 102.25), written like the card's Best Set and Previous.
                Text(History.previousText(s, cfg, unit: store.doc.unit, speedUnit: Labels.speedUnitOf(store.S), locale: .current, effort: true)).monospacedDigit()
                  .accessibilityIdentifier("detail-line-\(k)")
                  .foregroundStyle(WorkoutModel.hasCompletedWork(s) ? .primary : .secondary)
                // A set saved open says so in words, not only in grey (Finish as logged).
                if let mark = History.openMark(s) {
                  Spacer()
                  Text(mark).font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("detail-open-\(k)")
                }
              }
            }
            if JS.truthy(e["note"]) { Text(JS.string(e["note"])).font(.subheadline).foregroundStyle(.secondary) }
          } header: {
            HStack(spacing: 6) {
              Text(Today.exerciseName(e["id"]))
              if JS.arrayOf(w["prs"]).contains(e["id"] ?? .null) {
                Label("PR", systemImage: "trophy.fill").font(.footnote.weight(.semibold)).foregroundStyle(Theme.accent)
                  .accessibilityLabel("Personal record")
              }
            }
          }
        }
      }
    }
    .navigationTitle(JS.string(w?["name"]).isEmpty ? "Workout" : JS.string(w?["name"]))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      if canDelete { ToolbarItem(placement: .topBarTrailing) {
        // Red on sight, not only by role: the app tints toolbar words with the primary ink.
        Button("Delete", role: .destructive) { confirmDelete = true }
          .foregroundStyle(Color(.systemRed)).tint(Color(.systemRed)).frame(minWidth: 44, minHeight: 44)
          .accessibilityLabel("Delete workout").accessibilityIdentifier("delete-workout")
      } }
    }
    .alert("Delete this workout?", isPresented: $confirmDelete) {
      Button("Delete", role: .destructive) { store.apply([Sync.removeOp("workouts", key)]); dismiss() }
      Button("Cancel", role: .cancel) {}
    } message: { Text("It goes from every device. Records it set stay as they were.") }
  }
}

/// "2 PRs" with a trophy, in the accent: on a History card, a workout's detail and the Saved summary.
struct RecordsBadge: View {
  let count: Int
  var body: some View {
    Label(count == 1 ? "1 PR" : "\(count) PRs", systemImage: "trophy.fill")
      .font(.subheadline.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.accent)
      .accessibilityLabel(count == 1 ? "1 personal record" : "\(count) personal records")
      .accessibilityIdentifier("records-badge")
  }
}

/// The records a saved workout set (its `prs`, as Finish wrote them): each exercise and the heaviest load it lifted
/// there. Shared by the workout's detail and the Saved summary.
struct EarnedRecords: View {
  @Environment(GymStore.self) private var store
  let w: JSON
  var body: some View {
    ForEach(Array(JS.arrayOf(w["prs"]).enumerated()), id: \.offset) { _, id in
      let e = JS.arrayOf(w["entries"]).first { $0["id"] == id }
      let best = History.bestWeightForEntry(e)
      HStack(spacing: 10) {
        Image(systemName: "trophy.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
        Text(Today.exerciseName(id)).frame(maxWidth: .infinity, alignment: .leading)
        if best > 0 { Text("\(Labels.local(best, .current)) \(store.doc.unit)").monospacedDigit().foregroundStyle(.secondary) }
      }
      .accessibilityElement(children: .combine)
      .accessibilityLabel("Record, \(Today.exerciseName(id))\(best > 0 ? ", \(Labels.local(best, .current)) \(store.doc.unit)" : "")")
      .accessibilityIdentifier("record-\(JS.string(id))")
    }
  }
}
