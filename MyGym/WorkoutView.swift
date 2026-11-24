import SwiftUI

/// The running session: one card per exercise, a row per set (warm-ups first), the rest timer under it all.
/// Every edit is a GymKit Live call through the store; this file only lays it out.
struct WorkoutView: View {
  @Environment(GymStore.self) private var store
  @Binding var tab: AppTab
  @State private var confirmFinish = false
  @State private var confirmDiscard = false

  var body: some View {
    Group {
      if let a = store.active {
        session(a)
      } else {
        ContentUnavailableView {
          Label("No workout running", systemImage: "figure.strengthtraining.traditional")
        } description: {
          Text("Start one from Home.")
        } actions: {
          Button("Go to Home") { tab = .home }
        }
        .accessibilityIdentifier("screen.workout")
      }
    }
    .navigationTitle(store.active.map { JS.string($0["name"]) } ?? "Workout")
    .sheet(item: Binding(get: { store.summary.map(SummaryItem.init) }, set: { if $0 == nil { store.summary = nil } })) { item in
      SummaryView(finished: item.finished) { store.summary = nil; tab = .home }
    }
  }

  private func session(_ a: Obj) -> some View {
    let entries = JS.arrayOf(a["entries"])
    let units = History.supersetUnits(entries)
    return ScrollView {
      LazyVStack(spacing: 12) {
        ForEach(Array(units.enumerated()), id: \.offset) { _, unit in
          VStack(spacing: 8) {
            if unit.count > 1 {
              Text(Session.supersetMeta(entries, unit, onTarget: true).name.isEmpty ? "Superset" : Session.supersetMeta(entries, unit, onTarget: true).name)
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(unit, id: \.self) { idx in EntryCard(idx: idx, entry: entries[idx]) }
          }
        }
        Button(role: .destructive) { confirmDiscard = true } label: { Text("Discard workout") }
          .padding(.top, 8)
          .accessibilityIdentifier("discard")
      }
      .padding()
      .padding(.bottom, store.rest == nil ? 0 : 70)
    }
    .accessibilityIdentifier("screen.workout")
    .scrollDismissesKeyboard(.interactively)
    .overlay(alignment: .bottom) { if let r = store.rest { RestBar(rest: r) } }
    .toolbar {
      // .primaryAction, not .confirmationAction: iOS 26 fills a confirmation button with the tint, and white on
      // the dark-mode orange fails the contrast audit.
      ToolbarItem(placement: .primaryAction) {
        Button("Finish") { confirmFinish = true }
          .fontWeight(.semibold).buttonStyle(.borderedProminent).tint(Theme.accent).foregroundStyle(Theme.onAccent)
          .accessibilityIdentifier("finish")
      }
    }
    .confirmationDialog(finishTitle(a), isPresented: $confirmFinish, titleVisibility: .visible) {
      Button("Finish and save") { store.finish() }.accessibilityIdentifier("finish-confirm")
    }
    .confirmationDialog("Discard this workout?", isPresented: $confirmDiscard, titleVisibility: .visible) {
      Button("Discard workout", role: .destructive) { store.discard(); tab = .home }
    }
  }

  private func finishTitle(_ a: Obj) -> String {
    let done = History.setsDone(.object(a)), total = History.setUnitsTotal(a["entries"])
    if done == 0 { return "Nothing logged yet" }
    return done < total ? "Finish early? \(Today.num(total - done)) sets still unchecked." : "Finish workout?"
  }
}

private struct SummaryItem: Identifiable {
  let finished: Live.Finished
  var id: String { JS.string(finished.workout["id"]) }
}

/// One exercise of the session.
private struct EntryCard: View {
  @Environment(GymStore.self) private var store
  let idx: Int
  let entry: JSON

  var body: some View {
    let cfg: JSON = { var c = JS.objectOf(entry["target"]); c["id"] = entry["id"]; return .object(c) }()
    let mode = History.modeOf(cfg)
    let sets = JS.arrayOf(entry["sets"])
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(Today.exerciseName(entry["id"])).font(.headline)
        Spacer()
        if let why = entry["plan"]["why"]?.array?.first?.string { Text(Self.fill(why, entry["plan"]["why"]?.array ?? [])).font(.caption).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.trailing) }
      }
      ForEach(Array(sets.enumerated()), id: \.offset) { i, row in
        SetRow(idx: idx, i: i, row: row, number: Self.number(sets, i), mode: mode, cfg: cfg)
      }
      HStack {
        Button { store.addSet(idx) } label: { Label("Add set", systemImage: "plus") }.accessibilityIdentifier("add-set-\(idx)")
        Spacer()
        if mode != "cardio" { Button { store.addWarmup(idx) } label: { Label("Warm-up", systemImage: "flame") }.accessibilityIdentifier("add-warmup-\(idx)") }
        Spacer()
        Button(role: .destructive) { store.removeSet(idx, sets.count - 1) } label: { Label("Remove", systemImage: "minus") }
          .disabled(sets.count <= 1).accessibilityIdentifier("remove-set-\(idx)")
      }
      .font(.subheadline).buttonStyle(.borderless).padding(.top, 4)
    }
    .padding(12)
    .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
  }

  /// The number a set row shows: warm-ups and work sets each counted from 1, a timed L/R pair as one set.
  static func number(_ sets: [JSON], _ i: Int) -> String {
    let warm = WorkoutModel.isWarmupRow(sets[i])
    let n = sets.prefix(i + 1).filter { WorkoutModel.isWarmupRow($0) == warm }.count
    let shown = JS.truthy(sets[i]["side"]) ? (n + 1) / 2 : n
    return warm ? "W\(shown)" : "\(shown)"
  }

  /// "Every rep last time. {0} {1} more." with its numbers.
  static func fill(_ s: String, _ parts: [JSON]) -> String {
    var out = s
    for (k, v) in parts.dropFirst().enumerated() {
      let text = v.number.map { Today.num($0, decimals: 2) } ?? JS.string(v)
      out = out.replacingOccurrences(of: "{\(k)}", with: text)
    }
    return out
  }
}

/// One set: its number, the numbers it asks for, the tick.
private struct SetRow: View {
  @Environment(GymStore.self) private var store
  let idx: Int, i: Int
  let row: JSON
  let number: String
  let mode: String
  let cfg: JSON

  var body: some View {
    let done = JS.truthy(row["done"])
    HStack(spacing: 10) {
      Text(number).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 30, alignment: .leading)
      if WorkoutModel.isSideSet(row) {
        VStack(spacing: 4) {
          ForEach(["L", "R"], id: \.self) { side in
            HStack(spacing: 8) {
              Text(side).font(.caption.weight(.semibold)).frame(width: 14)
              NumberField(value: JS.number(row["sides"][side]["w"]), unit: store.doc.unit, step: Progression.weightIncrement(cfg, .string(store.doc.unit)), id: "w-\(idx)-\(i)-\(side)") { store.setSideField(idx, i, side, "w", $0) }
              NumberField(value: JS.number(row["sides"][side]["r"]), unit: "reps", step: 1, id: "r-\(idx)-\(i)-\(side)") { store.setSideField(idx, i, side, "r", $0) }
              TickButton(done: row["sides"][side]["done"] == .bool(true), id: "tick-\(idx)-\(i)-\(side)") { store.toggle(idx, i, side: side) }
            }
          }
        }
      } else {
        switch mode {
        case "cardio":
          NumberField(value: JS.number(row["min"]), unit: "min", step: 1, id: "min-\(idx)-\(i)") { store.setField(idx, i, "min", $0) }
          NumberField(value: JS.number(row["speed"]), unit: "km/h", step: 0.5, id: "speed-\(idx)-\(i)") { store.setField(idx, i, "speed", $0) }
        case "time":
          NumberField(value: JS.number(row["sec"]), unit: "s", step: 5, id: "sec-\(idx)-\(i)") { store.setField(idx, i, "sec", $0) }
          NumberField(value: JS.number(row["w"]), unit: store.doc.unit, step: Progression.weightIncrement(cfg, .string(store.doc.unit)), id: "w-\(idx)-\(i)") { store.setField(idx, i, "w", $0) }
        default:
          NumberField(value: JS.number(row["w"]), unit: store.doc.unit, step: Progression.weightIncrement(cfg, .string(store.doc.unit)), id: "w-\(idx)-\(i)") { store.setField(idx, i, "w", $0) }
          NumberField(value: JS.number(row["r"]), unit: JS.truthy(row["max"]) ? "max" : "reps", step: 1, id: "r-\(idx)-\(i)") { store.setField(idx, i, "r", $0) }
        }
        TickButton(done: done, id: "tick-\(idx)-\(i)") { store.toggle(idx, i) }
      }
    }
    .opacity(done ? 0.75 : 1)
  }
}

private struct TickButton: View {
  let done: Bool
  let id: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title2)
        .foregroundStyle(done ? Theme.accent : Color.secondary)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(done ? "Done" : "Not done")
    .accessibilityIdentifier(id)
  }
}

/// A number typed or stepped: − and + move by `step`, the field takes what you type and saves it when you leave it.
private struct NumberField: View {
  let value: Double
  let unit: String
  let step: Double
  let id: String
  let commit: (Double?) -> Void
  @State private var text = ""
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: 2) {
      Button { commit(Swift.max(0, Progression.addStep(.num(value.isNaN ? 0 : value), -step, step))) } label: { Image(systemName: "minus").frame(width: 22, height: 30) }
        .accessibilityLabel("Less \(unit)").accessibilityIdentifier("\(id)-minus")
      TextField(unit, text: $text)
        .keyboardType(.decimalPad).multilineTextAlignment(.center).font(.body.monospacedDigit())
        .frame(minWidth: 44).focused($focused)
        .accessibilityIdentifier(id)
        .onChange(of: focused) { _, now in if !now { save() } }
        .onSubmit(save)
      Button { commit(Progression.addStep(.num(value.isNaN ? 0 : value), step, step)) } label: { Image(systemName: "plus").frame(width: 22, height: 30) }
        .accessibilityLabel("More \(unit)").accessibilityIdentifier("\(id)-plus")
    }
    .buttonStyle(.borderless)
    .padding(.horizontal, 4)
    .background(Color(.tertiarySystemBackground), in: RoundedRectangle(cornerRadius: 8))
    .onAppear { text = shown }
    .onChange(of: value) { _, _ in if !focused { text = shown } }
  }

  private var shown: String { value.isNaN ? "" : Today.num(value, decimals: 2) }
  private func save() {
    let t = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
    if t.isEmpty { commit(nil); return }
    if let v = Double(t), v.isFinite, v >= 0, v != value { commit(v) } else { text = shown }
  }
}

/// The rest after a set: counting down, +30 s, skip. It ends by itself.
private struct RestBar: View {
  @Environment(GymStore.self) private var store
  let rest: GymStore.Rest

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { ctx in
      let left = rest.ends.timeIntervalSince(ctx.date)
      HStack {
        Image(systemName: "timer")
        Text(left > 0 ? "Rest \(History.fmtSec(.num(left.rounded(.up))))" : "Rest over").font(.headline.monospacedDigit())
          .accessibilityIdentifier("rest-time")
        Spacer()
        Button("+30 s") { store.addRest(30) }.accessibilityIdentifier("rest-plus")
        Button(left > 0 ? "Skip" : "OK") { store.skipRest() }.accessibilityIdentifier("rest-skip")
      }
      .padding()
      .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
      .padding(.horizontal)
      .padding(.bottom, 6)
    }
  }
}

/// After finishing: what was saved, and the records.
private struct SummaryView: View {
  let finished: Live.Finished
  let done: () -> Void

  var body: some View {
    NavigationStack {
      List {
        Section {
          LabeledContent("Sets", value: Today.num(History.workSetsDone(.object(finished.workout))))
          LabeledContent("Volume", value: Today.num(JS.number(finished.workout["vol"])))
        }
        if !finished.prs.isEmpty || !finished.e1prs.isEmpty {
          Section("Records") {
            ForEach(Array(finished.prs.enumerated()), id: \.offset) { _, id in Label(Today.exerciseName(id), systemImage: "trophy.fill") }
            ForEach(Array(finished.e1prs.enumerated()), id: \.offset) { _, r in
              Label("\(Today.exerciseName(r["id"])): est. 1RM \(Today.num(JS.number(r["est"])))", systemImage: "chart.line.uptrend.xyaxis")
            }
          }
        }
      }
      .navigationTitle("Workout saved")
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: done).accessibilityIdentifier("summary-done") } }
    }
    .accessibilityIdentifier("summary")
  }
}
