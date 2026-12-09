import SwiftUI

/// The running session as a log: a section per exercise, a line per set. One panel at the bottom holds the current set
/// (the next open one, or the line tapped) with its numbers big and one Done; the rest after a set counts down there.
/// Every edit is a GymKit Live call through the store; this file only lays it out.
struct WorkoutView: View {
  @Environment(GymStore.self) private var store
  @Binding var shown: Bool
  /// The set picked by a tap; nil follows the next open set.
  @State private var picked: Live.Cursor?
  @State private var sheet: Int?
  @State private var confirmFinish = false
  @State private var confirmDiscard = false

  var body: some View {
    Group {
      if let a = store.active { session(a) } else {
        // Finished or discarded: the summary (if any) shows over this, then the page closes.
        Color(.systemBackground).accessibilityIdentifier("screen.workout")
      }
    }
    .navigationTitle(store.active.map { JS.string($0["name"]) } ?? "Workout")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: Binding(get: { store.summary.map(SummaryItem.init) }, set: { if $0 == nil { store.summary = nil; shown = false } })) { item in
      SummaryView(finished: item.finished, unit: store.doc.unit) { store.summary = nil; shown = false }
    }
  }

  /// The tapped set while it is still open, else the next open one.
  private func current(_ a: Obj) -> Live.Cursor? {
    if let c = picked, let row = JS.arrayOf(a["entries"]).dropFirst(c.idx).first?["sets"]?.array?.dropFirst(c.i).first {
      let open = c.side.map { row["sides"][$0]["done"] != .bool(true) } ?? !JS.truthy(row["done"])
      if open { return c }
    }
    return Live.nextOpen(a)
  }

  private func session(_ a: Obj) -> some View {
    let entries = JS.arrayOf(a["entries"])
    let cur = current(a)
    return ScrollViewReader { proxy in List {
      Section {
        HStack {
          Text(timerInterval: Date(timeIntervalSince1970: JS.number(a["start"]) / 1000)...Date.distantFuture, countsDown: false)
          Spacer()
          Text(Today.setsLabel(.object(a)))
        }
        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
      }
      ForEach(History.supersetUnits(entries), id: \.self) { unit in
        ForEach(unit, id: \.self) { idx in
          Section {
            let sets = JS.arrayOf(entries[idx]["sets"])
            ForEach(Array(sets.enumerated()), id: \.offset) { i, row in
              SetLine(idx: idx, i: i, row: row, number: Self.number(sets, i), cfg: Self.cfg(entries[idx]), current: cur?.idx == idx && cur?.i == i) {
                picked = Live.Cursor(idx: idx, i: i, side: WorkoutModel.isSideSet(row) ? (row["sides"]["L"]["done"] == .bool(true) ? "R" : "L") : nil)
              }
              .id("\(idx)-\(i)")
            }
          } header: {
            ExerciseHeader(entry: entries[idx], superset: unit.count > 1 ? Session.supersetMeta(entries, unit, onTarget: true).name : nil, first: unit.first == idx) { sheet = idx }
          }
        }
      }
    }
    .listStyle(.plain)
    // The list follows the current set when Done moves it on (a tap that picked a set leaves the list where it is).
    .onChange(of: cur) { _, c in if let c, picked == nil { withAnimation { proxy.scrollTo("\(c.idx)-\(c.i)", anchor: .center) } } }
    }
    .accessibilityIdentifier("screen.workout")
    .scrollDismissesKeyboard(.interactively)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      Panel(active: a, cursor: cur, finish: { confirmFinish = true }) { picked = nil }
    }
    .sheet(item: Binding(get: { sheet.map(IndexItem.init) }, set: { sheet = $0?.i })) { item in
      if item.i < entries.count {
        NavigationStack {
          ExerciseDetail(id: entries[item.i]["id"] ?? .null, session: item.i)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { sheet = nil }.accessibilityIdentifier("exercise-done") } }
        }
      }
    }
    .alert(finishTitle(a), isPresented: $confirmFinish) {
      let done = History.setsDone(.object(a)), total = History.setUnitsTotal(a["entries"])
      if done < total {
        Button("Tick all and save") { store.finish(.tickAll) }
        if done > 0 { Button("Discard unfinished and save", role: .destructive) { store.finish(.dropUnfinished) } }
      } else {
        Button("Save") { store.finish() }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text(History.setsDone(.object(a)) < History.setUnitsTotal(a["entries"]) ? "Tick the open sets as done, or leave them out of the saved workout." : "Every set is ticked.")
    }
    .alert("Discard this workout?", isPresented: $confirmDiscard) {
      Button("Discard workout", role: .destructive) { store.discard(); shown = false }
      Button("Cancel", role: .cancel) {}
    } message: { Text("Nothing of it is saved.") }
    .toolbar {
      ToolbarItem(placement: .topBarLeading) {
        Button("Hide") { shown = false }.accessibilityIdentifier("hide-workout")
      }
      ToolbarItem(placement: .topBarTrailing) {
        Menu("More") {
          Toggle("Rest timer after each set", isOn: Binding(get: { store.autoRest }, set: { store.autoRest = $0 }))
            .accessibilityIdentifier("rest-toggle")
          Button("Save workout") { confirmFinish = true }.accessibilityIdentifier("finish")
          Divider()
          Button("Discard workout", role: .destructive) { confirmDiscard = true }.accessibilityIdentifier("discard")
        }
        .accessibilityIdentifier("workout-menu")
      }
    }
  }

  private func finishTitle(_ a: Obj) -> String {
    let done = History.setsDone(.object(a)), total = History.setUnitsTotal(a["entries"])
    if done == 0 { return "Nothing ticked yet" }
    let open = total - done
    return open > 0 ? "\(Today.num(open)) \(open == 1 ? "set" : "sets") still open" : "Save workout?"
  }

  static func cfg(_ entry: JSON) -> JSON { var c = JS.objectOf(entry["target"]); c["id"] = entry["id"]; return .object(c) }

  /// The number a set line shows: warm-ups and work sets each counted from 1, a timed L/R pair as one set.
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

private struct IndexItem: Identifiable { let i: Int; var id: Int { i } }
private struct SummaryItem: Identifiable {
  let finished: Live.Finished
  var id: String { JS.string(finished.workout["id"]) }
}

/// An exercise's name (tap: its page, with the picture, how-to and this session's note), then in grey the routine's
/// note for it (a machine setting), why today's numbers are what they are, and this session's note.
private struct ExerciseHeader: View {
  let entry: JSON
  let superset: String?
  let first: Bool
  let open: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if let superset, first { Text(superset.isEmpty ? "Superset" : superset).font(.caption).foregroundStyle(.secondary) }
      Button(action: open) {
        Text(Today.exerciseName(entry["id"])).font(.headline).foregroundStyle(Color(.label)).multilineTextAlignment(.leading)
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("exercise-\(JS.string(entry["id"]))")
      ForEach([entry["target"]?["note"]?.string, entry["plan"]["why"]?.array?.first?.string.map { WorkoutView.fill($0, entry["plan"]["why"]?.array ?? []) }, entry["note"]?.string]
        .compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }, id: \.self) { line in
        Text(line).font(.subheadline).foregroundStyle(Color(.secondaryLabel))
      }
    }
    .textCase(nil)
    .padding(.bottom, 4)
  }
}

/// One set: its number, what it holds (or held), the tick. A tap makes it the panel's set.
private struct SetLine: View {
  @Environment(GymStore.self) private var store
  let idx: Int, i: Int
  let row: JSON
  let number: String
  let cfg: JSON
  let current: Bool
  let pick: () -> Void

  var body: some View {
    let done = JS.truthy(row["done"])
    HStack(spacing: 8) {
      // Number and set read as one row, the whole of it the thing to tap (it picks the set for the panel).
      HStack(spacing: 8) {
        Text(number).font(.body.monospacedDigit()).foregroundStyle(.secondary).frame(width: 32, alignment: .leading)
        Text(Labels.setLabel(cfg["id"], row, cfg, speedUnit: Labels.speedUnitOf(store.S)))
          .font(.body.monospacedDigit().weight(current ? .semibold : .regular))
          .foregroundStyle(done || current ? .primary : .secondary)
          .lineLimit(2)
        Spacer(minLength: 4)
      }
      .frame(minHeight: 44)
      .contentShape(Rectangle())
      .accessibilityElement(children: .combine)
      .accessibilityAddTraits(.isButton)
      .accessibilityIdentifier("set-\(idx)-\(i)")
      if WorkoutModel.isSideSet(row) {
        ForEach(["L", "R"], id: \.self) { s in
          Tick(done: row["sides"][s]["done"] == .bool(true), side: s, id: "tick-\(idx)-\(i)-\(s)") { store.toggle(idx, i, side: s) }
        }
      } else {
        Tick(done: done, side: nil, id: "tick-\(idx)-\(i)") { store.toggle(idx, i) }
      }
    }
    .contentShape(Rectangle())
    .onTapGesture(perform: pick)
    .listRowBackground(current ? Color(.secondarySystemFill) : Color.clear)
    .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 8))
    .swipeActions {
      Button("Delete", role: .destructive) { store.removeSet(idx, i) }.accessibilityIdentifier("delete-set-\(idx)-\(i)")
      Button("Copy") { store.copySet(idx, i) }.tint(.gray)
    }
    .contextMenu {
      Button("Copy set") { store.copySet(idx, i) }
      if WorkoutModel.isWarmupRow(row) { Button("Count as a working set") { store.makeWork(idx, i) } }
      else if History.canBeWarmup(row) { Button("Make it a warm-up") { store.makeWarmup(idx, i) } }
      Button("Delete set", role: .destructive) { store.removeSet(idx, i) }
    }
  }
}

/// ✓ in a circle when done, an empty circle when not; "L"/"R" inside for a side.
private struct Tick: View {
  let done: Bool
  let side: String?
  let id: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      ZStack {
        Circle().strokeBorder(done ? Color.clear : Color.secondary, lineWidth: 1.5)
        Circle().fill(done ? Color.primary : Color.clear)
        if let side { Text(side).font(.caption.weight(.bold)).foregroundStyle(done ? Color(.systemBackground) : .secondary) }
        else if done { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(Color(.systemBackground)) }
      }
      .frame(width: 28, height: 28)
      .frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .accessibilityLabel([side.map { $0 == "L" ? "Left" : "Right" }, done ? "Done" : "Not done"].compactMap { $0 }.joined(separator: ", "))
    .accessibilityIdentifier(id)
  }
}

/// The bottom of the workout: the rest counting down after a set, and the current set with its numbers big, − and +,
/// and Done. With every set done: Save.
private struct Panel: View {
  @Environment(GymStore.self) private var store
  let active: Obj
  let cursor: Live.Cursor?
  let finish: () -> Void
  let advanced: () -> Void

  var body: some View {
    VStack(spacing: 12) {
      if let r = store.rest { RestLine(rest: r) }
      let entries = JS.arrayOf(active["entries"])
      if let c = cursor, c.idx < entries.count, let row = JS.arrayOf(entries[c.idx]["sets"]).dropFirst(c.i).first {
        let sets = JS.arrayOf(entries[c.idx]["sets"])
        let cfg = WorkoutView.cfg(entries[c.idx])
        let sideName = (c.side ?? row["side"]?.string).map { $0 == "L" ? " · left" : " · right" } ?? ""
        Text("\(Today.exerciseName(entries[c.idx]["id"])) · set \(WorkoutView.number(sets, c.i))\(sideName)")
          .font(.subheadline).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityIdentifier("panel-title")
        HStack(spacing: 12) {
          ForEach(fields(History.modeOf(cfg), row, c.side, cfg), id: \.key) { f in
            VStack(spacing: 2) {
              NumberField(value: f.value, unit: f.label, step: f.step, id: "\(f.key)-\(c.idx)-\(c.i)\(c.side.map { "-\($0)" } ?? "")",
                          font: .title2.weight(.semibold).monospacedDigit()) { v in
                if let s = c.side { store.setSideField(c.idx, c.i, s, f.key, v) } else { store.setField(c.idx, c.i, f.key, v) }
              }
              .id("\(c.idx)-\(c.i)-\(c.side ?? "")-\(f.key)")
              Text(f.label).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        Button("Done") { store.toggle(c.idx, c.i, side: c.side); advanced() }
          .buttonStyle(PrimaryButton()).accessibilityIdentifier("panel-done")
      } else {
        Button("Save workout", action: finish).buttonStyle(PrimaryButton()).accessibilityIdentifier("finish-panel")
      }
    }
    .padding(.horizontal).padding(.vertical, 10)
    .background(.bar)
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("panel")
  }

  struct Field { let key: String, label: String, step: Double, value: Double }
  private func fields(_ mode: String, _ row: JSON, _ side: String?, _ cfg: JSON) -> [Field] {
    let src: JSON? = side.map { row["sides"][$0] ?? .null } ?? row
    let unit = store.doc.unit, inc = Progression.weightIncrement(cfg, .string(unit))
    func f(_ k: String, _ l: String, _ s: Double) -> Field { Field(key: k, label: l, step: s, value: JS.number(src[k])) }
    switch mode {
    case "cardio": return [f("min", "min", 1), f("speed", Labels.speedUnitOf(store.S), 0.5)]
    case "time": return [f("sec", "s", 5), f("w", unit, inc)]
    default: return [f("w", unit, inc), f("r", JS.truthy(row["max"]) ? "max" : "reps", 1)]
    }
  }
}

/// "Rest 1:23", +30 s, Skip. It ends by itself.
private struct RestLine: View {
  @Environment(GymStore.self) private var store
  let rest: GymStore.Rest

  var body: some View {
    TimelineView(.periodic(from: .now, by: 1)) { ctx in
      let left = rest.ends.timeIntervalSince(ctx.date)
      HStack {
        Text(left > 0 ? "Rest \(History.fmtSec(.num(left.rounded(.up))))" : "Rest over").font(.title3.weight(.semibold).monospacedDigit())
          .accessibilityIdentifier("rest-time")
        Spacer()
        Button { store.addRest(30) } label: { Text("+30 s").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
          .accessibilityIdentifier("rest-plus")
        Button { store.skipRest() } label: { Text(left > 0 ? "Skip" : "OK").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
          .padding(.leading, 8).accessibilityIdentifier("rest-skip")
      }
    }
  }
}

/// After saving: how long, how many sets, the volume, the records. Then Done.
private struct SummaryView: View {
  let finished: Live.Finished
  let unit: String
  let done: () -> Void

  var body: some View {
    let w = JSON.object(finished.workout)
    let vol = JS.number(w["vol"])
    NavigationStack {
      List {
        Section {
          Text("\(Today.num(vol)) \(unit)").font(.largeTitle.weight(.bold).monospacedDigit())
            .accessibilityIdentifier("summary-volume")
          Text("volume · \(Today.sessionLine(w))").foregroundStyle(.secondary).accessibilityIdentifier("summary-line")
        }
        if !finished.prs.isEmpty || !finished.e1prs.isEmpty {
          Section("Records") {
            ForEach(Array(finished.prs.enumerated()), id: \.offset) { _, id in Text(Today.exerciseName(id)) }
            ForEach(Array(finished.e1prs.enumerated()), id: \.offset) { _, r in
              Text("\(Today.exerciseName(r["id"])) · est. 1RM \(Today.num(JS.number(r["est"]))) \(unit)")
            }
          }
        }
      }
      .listStyle(.plain)
      .navigationTitle("Saved")
      .navigationBarTitleDisplayMode(.inline)
      .safeAreaInset(edge: .bottom) {
        Button("Done", action: done).buttonStyle(PrimaryButton()).accessibilityIdentifier("summary-done").padding()
      }
    }
    .onAppear { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    .accessibilityElement(children: .contain)  // a container: its own id must not replace the buttons' ids
    .accessibilityIdentifier("summary")
  }
}

/// A number typed or stepped: − and + move by `step`, the field takes what you type and saves it when you leave it.
struct NumberField: View {
  let value: Double
  let unit: String
  let step: Double
  let id: String
  var font: Font = .body.monospacedDigit()
  /// Commit each valid number as it is typed, not only when the field is left: in a sheet, Save or Done closes it
  /// before the field loses focus, and the number typed last was lost.
  var live = false
  let commit: (Double?) -> Void
  @State private var text = ""
  @FocusState private var focused: Bool

  var body: some View {
    HStack(spacing: 0) {
      Button { commit(Swift.max(0, Progression.addStep(.num(value.isNaN ? 0 : value), -step, step))) } label: { Image(systemName: "minus").frame(width: 44, height: 44).contentShape(Rectangle()) }
        .accessibilityLabel("Less \(unit)").accessibilityIdentifier("\(id)-minus")
      TextField(unit, text: $text)
        .keyboardType(.decimalPad).multilineTextAlignment(.center).font(font)
        .frame(minWidth: 40).focused($focused)
        .accessibilityIdentifier(id)
        .onChange(of: focused) { _, now in if !now { save() } }
        .onChange(of: text) { _, t in if live, focused, let v = Self.parse(t), v != value { commit(v) } }
        .onSubmit(save)
      Button { commit(Progression.addStep(.num(value.isNaN ? 0 : value), step, step)) } label: { Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle()) }
        .accessibilityLabel("More \(unit)").accessibilityIdentifier("\(id)-plus")
    }
    .foregroundStyle(.primary)
    .buttonStyle(.borderless)
    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
    .onAppear { text = shown }
    .onChange(of: value) { _, _ in if !focused { text = shown } }
  }

  private var shown: String { value.isNaN ? "" : Today.num(value, decimals: 2) }
  static func parse(_ text: String) -> Double? {
    let t = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
    guard let v = Double(t), v.isFinite, v >= 0 else { return nil }
    return v
  }
  private func save() {
    if text.trimmingCharacters(in: .whitespaces).isEmpty { commit(nil); return }
    if let v = Self.parse(text) { if v != value { commit(v) } } else { text = shown }
  }
}

/// A label whose whole row is the button and at least 44 points tall (Apple's minimum tap target).
struct TapTarget: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) { configuration.icon; configuration.title }
      .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
  }
}
