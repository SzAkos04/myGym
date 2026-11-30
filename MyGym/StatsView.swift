import Charts
import SwiftUI

/// The Stats tab: the last twelve weeks, body weight, your strongest lifts' trends, and the history of every workout.
struct StatsView: View {
  @Environment(GymStore.self) private var store
  @State private var weighIn = false

  var body: some View {
    let iso = Dates.todayISO()
    let weeks = Stats.weeks(store.S, iso, count: 12)
    let bw = Stats.bodyweight(store.S)
    let unit = store.doc.unit
    List {
      Section {
        NavigationLink { HistoryView() } label: {
          Label("History · \(store.doc.workouts.count) workouts", systemImage: "clock.arrow.circlepath").frame(minHeight: 44)
        }
        .accessibilityIdentifier("open-history")
      }
      Section("Last 12 weeks") {
        let total = weeks.reduce(0) { $0 + $1.workouts }
        let vol = Stats.volumeScale(unit)
        HStack {
          stat("\(total)", total == 1 ? "workout" : "workouts")
          stat(Labels.num(.num(weeks.reduce(0) { $0 + $1.volume } / vol.divisor)), "\(vol.label) volume")
          stat(Labels.num(.num(weeks.reduce(0) { $0 + $1.minutes } / 60)), "hours")
        }
        Chart(weeks, id: \.start) { w in
          BarMark(x: .value("Week", Dates.noon(w.start) ?? Date(), unit: .weekOfYear), y: .value("Volume", w.volume / vol.divisor))
            .foregroundStyle(Theme.accent)
        }
        .chartYAxisLabel(vol.label)
        .frame(height: 160)
        .accessibilityLabel("Volume per week, in \(vol.label == "t" ? "tonnes" : "thousands of pounds")")
        .accessibilityIdentifier("volume-chart-\(vol.label)")
      }
      Section {
        if bw.count >= 2, let lo = bw.map(\.w).min(), let hi = bw.map(\.w).max() {
          Chart(bw.suffix(120), id: \.d) { p in
            LineMark(x: .value("Day", Dates.noon(p.d) ?? Date()), y: .value("Weight", p.w)).foregroundStyle(Theme.accent)
          }
          .chartYScale(domain: (lo - 1)...(hi + 1))
          .frame(height: 160)
          .accessibilityLabel("Body weight over time")
        }
        if let last = bw.last { LabeledContent("Latest", value: "\(Labels.num(.num(last.w))) \(unit) · \(Self.day(last.d))") }
        Button { weighIn = true } label: { Label("Log weigh-in", systemImage: "scalemass").frame(minHeight: 44) }
          .accessibilityIdentifier("log-weighin")
      } header: { Text("Body weight") }
      let top = Stats.topExercises(store.S, limit: 6)
      if !top.isEmpty {
        Section("Strength") {
          ForEach(top, id: \.self) { id in
            NavigationLink { ExerciseDetail(id: id) } label: { StrengthRow(id: id) }
          }
        }
      }
    }
    .accessibilityIdentifier("screen.stats")
    .navigationTitle("Stats")
    .sheet(isPresented: $weighIn) { WeighInSheet() }
  }

  private func stat(_ value: String, _ label: String) -> some View {
    VStack(spacing: 2) {
      Text(value).font(.title2.weight(.bold).monospacedDigit()).foregroundStyle(Theme.accent)
      Text(label).font(.caption).foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity)
  }

  static func day(_ iso: String) -> String {
    Dates.noon(iso).map { $0.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "en_GB"))) } ?? iso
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
          Text("est. 1RM \(Labels.num(.num(best))) \(store.doc.unit)").font(.subheadline).foregroundStyle(.secondary)
        }
      }
      Spacer()
      if pts.count >= 2 {
        Chart(Array(pts.enumerated()), id: \.offset) { p in
          LineMark(x: .value("n", p.offset), y: .value("1RM", p.element)).foregroundStyle(Theme.accent)
        }
        .chartXAxis(.hidden).chartYAxis(.hidden).chartYScale(domain: .automatic(includesZero: false))
        .frame(width: 90, height: 36).accessibilityHidden(true)
      }
    }
    .frame(minHeight: 44)
  }
}

/// Today's body weight (one a day: a second one today replaces the first, as on the web).
private struct WeighInSheet: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State private var w: Double = .nan

  var body: some View {
    NavigationStack {
      Form {
        Section {
          NumberField(value: w, unit: store.doc.unit, step: 0.1, id: "weighin", live: true) { w = $0 ?? .nan }
            .frame(maxWidth: .infinity)
        } footer: { Text("Today, \(StatsView.day(Dates.todayISO())).") }
      }
      .navigationTitle("Weigh-in")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            store.apply([Stats.weighInOp(Dates.todayISO(), (w * 10).rounded() / 10, now: Date().timeIntervalSince1970 * 1000)])
            dismiss()
          }
          .disabled(!(w > 0)).accessibilityIdentifier("weighin-save")
        }
      }
      .onAppear { if w.isNaN { w = Stats.bodyweight(store.S).last?.w ?? .nan } }
    }
    .presentationDetents([.medium])
  }
}

/// Every workout, newest first, by month.
struct HistoryView: View {
  @Environment(GymStore.self) private var store

  var body: some View {
    let ws = store.doc.workouts.enumerated().reversed().map { (i: $0.offset, w: $0.element) }
    let months = Dictionary(grouping: ws) { String((History.workoutDay($0.w) ?? "").prefix(7)) }
    List {
      if ws.isEmpty { Text("No workouts yet.").foregroundStyle(.secondary) }
      ForEach(months.keys.sorted(by: >), id: \.self) { m in
        Section(Self.month(m)) {
          ForEach(months[m]!, id: \.i) { item in
            NavigationLink { WorkoutDetail(key: Sync.workoutKey(item.w)) } label: { HistoryRow(w: item.w) }
              .accessibilityIdentifier("workout-\(Sync.workoutKey(item.w))")
          }
        }
      }
    }
    .navigationTitle("History")
    .accessibilityIdentifier("screen.history")
  }

  static func month(_ ym: String) -> String {
    Dates.noon(ym + "-01").map { $0.formatted(.dateTime.month(.wide).year().locale(Locale(identifier: "en_GB"))) } ?? ym
  }
}

private struct HistoryRow: View {
  @Environment(GymStore.self) private var store
  let w: JSON
  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      HStack {
        Text(JS.string(w["name"]).isEmpty ? "Workout" : JS.string(w["name"])).font(.headline)
        if !JS.arrayOf(w["prs"]).isEmpty { Image(systemName: "trophy.fill").foregroundStyle(Theme.accent).accessibilityLabel("Record") }
      }
      Text([History.workoutDay(w).map(StatsView.day), Today.sessionLine(w)].compactMap { $0 }.joined(separator: " · "))
        .font(.subheadline).foregroundStyle(.secondary)
    }
    .frame(minHeight: 44)
  }
}

/// One saved workout: every exercise with its sets as the web writes them; it can be deleted.
private struct WorkoutDetail: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let key: String
  @State private var confirmDelete = false

  var body: some View {
    let w = store.doc.workouts.first { Sync.workoutKey($0) == key }
    List {
      if let w {
        Section {
          if let day = History.workoutDay(w) { LabeledContent("Day", value: StatsView.day(day)) }
          LabeledContent("Session", value: Today.sessionLine(w))
          if JS.truthy(w["note"]) { Text(JS.string(w["note"])) }
        }
        ForEach(Array(JS.arrayOf(w["entries"]).enumerated()), id: \.offset) { _, e in
          Section(Today.exerciseName(e["id"])) {
            let cfg: JSON = { var c = JS.objectOf(e["target"]); c["id"] = e["id"]; return .object(c) }()
            ForEach(Array(JS.arrayOf(e["sets"]).enumerated()), id: \.offset) { k, s in
              HStack {
                Text(WorkoutModel.isWarmupRow(s) ? "W" : "\(k + 1)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24, alignment: .leading)
                Text(Labels.setLabel(e["id"], s, cfg, speedUnit: Labels.speedUnitOf(store.S))).monospacedDigit()
                  .foregroundStyle(WorkoutModel.hasCompletedWork(s) ? .primary : .secondary)
              }
            }
            if JS.truthy(e["note"]) { Text(JS.string(e["note"])).font(.subheadline).foregroundStyle(.secondary) }
          }
        }
      }
    }
    .navigationTitle(JS.string(w?["name"]).isEmpty ? "Workout" : JS.string(w?["name"]))
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button(role: .destructive) { confirmDelete = true } label: { Image(systemName: "trash").frame(minWidth: 44, minHeight: 44) }
          .accessibilityLabel("Delete workout").accessibilityIdentifier("delete-workout")
      }
    }
    .alert("Delete this workout?", isPresented: $confirmDelete) {
      Button("Delete", role: .destructive) { store.apply([Sync.removeOp("workouts", key)]); dismiss() }
      Button("Cancel", role: .cancel) {}
    } message: { Text("It goes from every device. Records it set stay as they were.") }
  }
}
