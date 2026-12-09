import SwiftUI

/// The running session, Strong's way: one scrolling list, an exercise after another in routine order, and in each row
/// the set's number, what that set was last time (Previous, read-only), today's weight and reps typed straight into the
/// row, and the tick. Timed, cardio and per-side sets keep one line that opens a small panel for their numbers.
/// Every edit is a GymKit Live call through the store; this file only lays it out.
struct WorkoutView: View {
  @Environment(GymStore.self) private var store
  @Binding var shown: Bool
  /// A timed, cardio or per-side set tapped: the panel holds its numbers until Done or ✕.
  @State private var picked: Live.Cursor?
  @State private var sheet: Int?
  @State private var adding = false
  @State private var confirmFinish = false
  @State private var confirmDiscard = false

  var body: some View {
    Group {
      if let a = store.active { session(a) } else {
        // Finished or discarded: the summary (if any) shows over this, then the page closes.
        Color(.systemBackground).accessibilityIdentifier("screen.workout")
      }
    }
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: Binding(get: { store.summary.map(SummaryItem.init) }, set: { if $0 == nil { store.summary = nil; shown = false } })) { item in
      SummaryView(finished: item.finished, unit: store.doc.unit) { store.summary = nil; shown = false }
    }
  }

  /// The tapped panel set while it is still there and open.
  private func current(_ a: Obj) -> Live.Cursor? {
    guard let c = picked, let row = JS.arrayOf(a["entries"]).dropFirst(c.idx).first?["sets"]?.array?.dropFirst(c.i).first else { return nil }
    let open = c.side.map { row["sides"][$0]["done"] != .bool(true) } ?? !JS.truthy(row["done"])
    return open ? c : nil
  }

  private func session(_ a: Obj) -> some View {
    let entries = JS.arrayOf(a["entries"])
    let cur = current(a)
    let started = Date(timeIntervalSince1970: JS.number(a["start"]) / 1000)
    return List {
      Section {
        VStack(alignment: .leading, spacing: 6) {
          HStack(alignment: .firstTextBaseline) {
            Text(JS.string(a["name"])).font(.title.weight(.bold)).foregroundStyle(.primary).accessibilityAddTraits(.isHeader).accessibilityIdentifier("workout-name")
            Spacer()
            Menu {
              Button("Add exercise", systemImage: "plus") { adding = true }
              Divider()
              Button("Discard workout", systemImage: "trash", role: .destructive) { confirmDiscard = true }.accessibilityIdentifier("discard")
            } label: { OverflowLabel() }
              .accessibilityLabel("Workout options").accessibilityIdentifier("workout-menu")
          }
          Label { Text(started.formatted(.dateTime.year().month(.abbreviated).day())) } icon: { Image(systemName: "calendar") }
          Label { Text(timerInterval: started...Date.distantFuture, countsDown: false).monospacedDigit() } icon: { Image(systemName: "clock") }
            .accessibilityElement(children: .combine).accessibilityLabel("Elapsed")
        }
        .font(.subheadline).foregroundStyle(.secondary)
        .listRowSeparator(.hidden)
      }
      ForEach(History.supersetUnits(entries), id: \.self) { unit in
        ForEach(unit, id: \.self) { idx in
          Section {
            let sets = JS.arrayOf(entries[idx]["sets"])
            let cfg = Self.cfg(entries[idx])
            // Read from earlier workouts only (and today's warm-up/work layout), never from today's typed numbers.
            let prev = History.previousLabels(store.S, entries[idx], active: .object(a), locale: .current)
            if History.modeOf(cfg) == "reps" && !History.isPerSide(cfg) { SetHeader(unit: Self.unitLabel(cfg, store.doc.unit)) }
            ForEach(Array(sets.enumerated()), id: \.offset) { i, row in
              SetLine(idx: idx, i: i, row: row, number: Self.number(sets, i), cfg: cfg, previous: i < prev.count ? prev[i] : nil,
                      current: cur?.idx == idx && cur?.i == i) {
                picked = Live.Cursor(idx: idx, i: i, side: WorkoutModel.isSideSet(row) ? (row["sides"]["L"]["done"] == .bool(true) ? "R" : "L") : nil)
              }
            }
            Button { store.addSet(idx) } label: {
              Label("Add Set", systemImage: "plus").font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add set, \(Today.exerciseName(entries[idx]["id"]))")
            .accessibilityIdentifier("add-set-\(idx)")
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 14, trailing: 16))
          } header: {
            ExerciseHeader(entry: entries[idx], superset: unit.count > 1 ? Session.supersetMeta(entries, unit, onTarget: true).name : nil,
                           first: unit.first == idx, open: { sheet = idx }, warmup: { store.addWarmup(idx) })
          }
        }
      }
      Section {
        Button { adding = true } label: {
          Text("Add Exercise").font(.headline).foregroundStyle(Theme.accent).frame(maxWidth: .infinity, minHeight: 44)
            .background(Theme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain).accessibilityIdentifier("add-exercise-live")
        .listRowSeparator(.hidden)
      }
    }
    .listStyle(.plain)
    .listSectionSpacing(4)
    .accessibilityIdentifier("screen.workout")
    .scrollDismissesKeyboard(.interactively)
    .safeAreaInset(edge: .bottom, spacing: 0) {
      if store.rest != nil || cur != nil {
        Panel(active: a, cursor: cur) { picked = nil }
      }
    }
    .onAppear { if entries.isEmpty { adding = true } }
    .sheet(isPresented: $adding) {
      NavigationStack {
        ExercisesView { id in store.addExercise(id); adding = false }
          .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { adding = false } } }
      }
      .environment(store)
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
      ToolbarItemGroup(placement: .topBarLeading) {
        Button { shown = false } label: { Image(systemName: "chevron.down") }
          .accessibilityLabel("Hide").accessibilityIdentifier("hide-workout")
        Menu {
          Toggle("Rest timer after each set", isOn: Binding(get: { store.autoRest }, set: { store.autoRest = $0 }))
            .accessibilityIdentifier("rest-toggle")
        } label: { Image(systemName: store.autoRest ? "timer" : "timer.circle") }
          .accessibilityLabel("Rest timer, \(store.autoRest ? "on" : "off")").accessibilityIdentifier("rest-menu")
      }
      ToolbarItem(placement: .principal) {
        Text(timerInterval: started...Date.distantFuture, countsDown: false)
          .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).accessibilityLabel("Elapsed time")
      }
      ToolbarItem(placement: .topBarTrailing) {
        Button("Finish") { confirmFinish = true }.buttonStyle(FinishButton()).accessibilityIdentifier("finish")
      }
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
          .accessibilityIdentifier("keyboard-done")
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

  /// A set typed in its row: weight and reps of one side, no drops or rest-pause bursts. The rest open the panel.
  static func inline(_ cfg: JSON, _ row: JSON) -> Bool {
    History.modeOf(cfg) == "reps" && !History.isPerSide(cfg) && !WorkoutModel.isSideSet(row)
      && WorkoutModel.dropsOf(row).isEmpty && WorkoutModel.clustersOf(row).isEmpty
  }
  /// The weight column's name: "+kg" added to the body, "−kg" of assistance, "kg ea" per dumbbell, else the unit.
  static func unitLabel(_ cfg: JSON, _ unit: String) -> String {
    if History.isBw(cfg) { return "+\(unit)" }
    if Exercises.isAssisted(cfg) { return "−\(unit)" }
    return Dumbbells.dbLoadOf(cfg["dbLoad"]) == "each" ? "\(unit) ea" : unit
  }
  static let dash = "—"

  /// The number a set line shows: warm-ups as W, work sets counted from 1, a timed L/R pair as one set.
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

/// ⋯ on an accent-tinted chip, at least 44 points to tap.
struct OverflowLabel: View {
  var body: some View {
    Image(systemName: "ellipsis").font(.body.weight(.bold)).foregroundStyle(Theme.accent)
      .frame(width: 40, height: 28).background(Theme.accent.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
      .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
  }
}

/// An exercise's name in the accent (tap: its page with the how-to and this session's note) and ⋯; under it the
/// routine's setup note for it (a seat position, a machine setting) on a band, then this session's note and why
/// today's numbers are what they are. No note, no band.
private struct ExerciseHeader: View {
  let entry: JSON
  let superset: String?
  let first: Bool
  let open: () -> Void
  let warmup: () -> Void

  var body: some View {
    let id = JS.string(entry["id"])
    let setup = (entry["target"]?["note"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let more = [entry["note"]?.string, entry["plan"]["why"]?.array?.first?.string.map { WorkoutView.fill($0, entry["plan"]["why"]?.array ?? []) }]
      .compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    VStack(alignment: .leading, spacing: 4) {
      if let superset, first { Text(superset.isEmpty ? "Superset" : superset).font(.caption).foregroundStyle(.secondary) }
      HStack(alignment: .center) {
        Button(action: open) {
          Text(Today.exerciseName(entry["id"])).font(.headline).foregroundStyle(Theme.accent).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("exercise-\(id)")
        Menu {
          Button("How-to, history and note", systemImage: "info.circle", action: open)
          Button("Add a warm-up set", systemImage: "flame", action: warmup)
        } label: { OverflowLabel() }
          .accessibilityLabel("Options, \(Today.exerciseName(entry["id"]))").accessibilityIdentifier("exercise-menu-\(id)")
      }
      if !setup.isEmpty {
        Text(setup).font(.subheadline).foregroundStyle(Color(.label))
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, 10).padding(.vertical, 6)
          .background(Color.yellow.opacity(0.2), in: RoundedRectangle(cornerRadius: 8))
          .accessibilityLabel("Setup note: \(setup)").accessibilityIdentifier("setup-note-\(id)")
      }
      ForEach(more, id: \.self) { line in Text(line).font(.footnote).foregroundStyle(Color(.secondaryLabel)) }
    }
    .textCase(nil)
    .padding(.top, 8).padding(.bottom, 2)
  }
}

/// The column names over a strength exercise's sets (VoiceOver reads them in each row instead).
private struct SetHeader: View {
  @Environment(\.dynamicTypeSize) private var dynamicType
  let unit: String
  var body: some View {
    if !dynamicType.isAccessibilitySize {
      HStack(spacing: SetLine.gap) {
        Text("Set").frame(width: SetLine.numberWidth)
        Text("Previous").frame(maxWidth: .infinity)
        Text(unit).frame(width: SetLine.cellWidth)
        Text("Reps").frame(width: SetLine.cellWidth)
        Image(systemName: "checkmark").frame(width: SetLine.tickWidth)
      }
      .font(.footnote.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
      .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
      .listRowSeparator(.hidden)
      .accessibilityHidden(true)
    }
  }
}

/// One set: its number (W for a warm-up), last time's same set (Previous, read-only), today's weight and reps typed in
/// place, and the tick. A set that does not fit two numbers shows today's line instead and a tap opens the panel.
private struct SetLine: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dynamicTypeSize) private var dynamicType
  let idx: Int, i: Int
  let row: JSON
  let number: String
  let cfg: JSON
  let previous: String?
  let current: Bool
  let pick: () -> Void

  static let numberWidth: CGFloat = 32, cellWidth: CGFloat = 64, tickWidth: CGFloat = 44, gap: CGFloat = 8

  var body: some View {
    let done = JS.truthy(row["done"])
    let warm = WorkoutModel.isWarmupRow(row)
    let inline = WorkoutView.inline(cfg, row)
    let spoken = warm ? "Warm-up \(number.dropFirst())" : "Set \(number)"
    let prevText = Text(previous ?? WorkoutView.dash)
      .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
    let lead = HStack(spacing: SetLine.gap) {
      Text(warm ? "W" : number).font(.subheadline.weight(.bold).monospacedDigit())
        .foregroundStyle(warm ? Theme.accent : .primary)
        .frame(width: Self.numberWidth, height: 28)
        .background(warm ? Theme.accent.opacity(0.18) : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 6))
      prevText.frame(maxWidth: .infinity)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(spoken), previous \(previous ?? "none")\(inline ? "" : ", \(Labels.setLabel(cfg["id"], row, cfg, speedUnit: Labels.speedUnitOf(store.S)))")")
    .accessibilityIdentifier("set-\(idx)-\(i)")

    Group {
      if inline {
        let cells = HStack(spacing: Self.gap) {
          CellField(value: JS.isNullish(row["w"]) ? nil : JS.number(row["w"]), id: "w-\(idx)-\(i)",
                    label: "\(spoken), \(WorkoutView.unitLabel(cfg, store.doc.unit))") { store.setField(idx, i, "w", $0) }
            .frame(width: dynamicType.isAccessibilitySize ? nil : Self.cellWidth)
          CellField(value: JS.isNullish(row["r"]) ? nil : JS.number(row["r"]), id: "r-\(idx)-\(i)", label: "\(spoken), reps") { store.setField(idx, i, "r", $0) }
            .frame(width: dynamicType.isAccessibilitySize ? nil : Self.cellWidth)
          Tick(done: done, side: nil, label: spoken, id: "tick-\(idx)-\(i)") { store.toggle(idx, i) }
        }
        if dynamicType.isAccessibilitySize {
          VStack(alignment: .leading, spacing: 6) { lead; cells }
        } else {
          HStack(spacing: Self.gap) { lead; cells }
        }
      } else {
        HStack(spacing: Self.gap) {
          Button(action: pick) {
            VStack(alignment: .leading, spacing: 2) {
              lead
              Text(Labels.setLabel(cfg["id"], row, cfg, speedUnit: Labels.speedUnitOf(store.S)))
                .font(.body.monospacedDigit().weight(current ? .semibold : .regular)).lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          if WorkoutModel.isSideSet(row) {
            ForEach(["L", "R"], id: \.self) { s in
              Tick(done: row["sides"][s]["done"] == .bool(true), side: s, label: spoken, id: "tick-\(idx)-\(i)-\(s)") { store.toggle(idx, i, side: s) }
            }
          } else {
            Tick(done: done, side: nil, label: spoken, id: "tick-\(idx)-\(i)") { store.toggle(idx, i) }
          }
        }
      }
    }
    .padding(.vertical, 2)
    .listRowBackground(done ? Color.green.opacity(0.16) : current ? Color(.secondarySystemFill) : Color.clear)
    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    .listRowSeparator(.hidden)
    .swipeActions {
      Button("Delete", role: .destructive) { store.removeSet(idx, i) }.accessibilityIdentifier("delete-set-\(idx)-\(i)")
      Button("Copy") { store.copySet(idx, i) }.tint(.gray)
    }
    .contextMenu {
      Button("Copy set") { store.copySet(idx, i) }
      if warm { Button("Count as a working set") { store.makeWork(idx, i) } }
      else if History.canBeWarmup(row) { Button("Make it a warm-up") { store.makeWarmup(idx, i) } }
      Button("Delete set", role: .destructive) { store.removeSet(idx, i) }
    }
  }
}

/// A number typed in its row on a quiet surface. Focused, it starts empty with the set's number as the hint, so what
/// is typed replaces it; every valid number is saved as it is typed ("17,5" or "17.5"); left empty, the set keeps its own.
private struct CellField: View {
  let value: Double?
  let id: String
  let label: String
  let commit: (Double?) -> Void
  @State private var text = ""
  @FocusState private var focused: Bool

  var body: some View {
    TextField("", text: $text, prompt: Text(shown).foregroundStyle(.secondary))
      .keyboardType(.decimalPad)
      .multilineTextAlignment(.center)
      .font(.body.weight(.semibold).monospacedDigit())
      .lineLimit(1).minimumScaleFactor(0.6)
      .focused($focused)
      .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
      .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
      .overlay(RoundedRectangle(cornerRadius: 8).stroke(focused ? Theme.accent : .clear, lineWidth: 1.5))
      .accessibilityLabel(label)
      .accessibilityValue(shown.isEmpty ? "empty" : shown)
      .accessibilityIdentifier(id)
      .onAppear { text = shown }
      .onChange(of: focused) { _, now in text = now ? "" : shown }
      .onChange(of: value) { _, _ in if !focused { text = shown } }
      .onChange(of: text) { _, t in
        guard focused, let v = NumberField.parse(t), v != value else { return }
        commit(v)
      }
  }

  private var shown: String { value.map { Labels.local($0, .current) } ?? "" }
}

/// Green when done, a quiet square when not; "L"/"R" inside for a side.
private struct Tick: View {
  let done: Bool
  let side: String?
  let label: String
  let id: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      ZStack {
        RoundedRectangle(cornerRadius: 8).fill(done ? Theme.go : Color(.tertiarySystemFill))
        if let side { Text(side).font(.subheadline.weight(.bold)).foregroundStyle(done ? Theme.onGo : .secondary) }
        else { Image(systemName: "checkmark").font(.subheadline.weight(.bold)).foregroundStyle(done ? Theme.onGo : .secondary) }
      }
      .frame(width: 40, height: 40)
      .frame(width: SetLine.tickWidth, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .accessibilityLabel([label, side.map { $0 == "L" ? "left" : "right" }].compactMap { $0 }.joined(separator: ", "))
    .accessibilityValue(done ? "Done" : "Not done")
    .accessibilityAddTraits(done ? .isSelected : [])
    .accessibilityIdentifier(id)
  }
}

/// The toolbar's Finish: a filled green word, set apart from the orange of the exercises.
struct FinishButton: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.headline).foregroundStyle(Theme.onGo)
      .padding(.horizontal, 14).frame(minHeight: 34)
      .background(Theme.go.opacity(configuration.isPressed ? 0.8 : 1), in: RoundedRectangle(cornerRadius: 8))
      .frame(minHeight: 44).contentShape(Rectangle())
  }
}

/// The bottom of the workout: the rest counting down after a set, and a timed, cardio or per-side set tapped, with its
/// numbers big, − and +, and Done. Ordinary sets never come here: they are typed in their row.
private struct Panel: View {
  @Environment(GymStore.self) private var store
  let active: Obj
  let cursor: Live.Cursor?
  let close: () -> Void

  var body: some View {
    VStack(spacing: 12) {
      if let r = store.rest { RestLine(rest: r) }
      let entries = JS.arrayOf(active["entries"])
      if let c = cursor, c.idx < entries.count, let row = JS.arrayOf(entries[c.idx]["sets"]).dropFirst(c.i).first {
        let sets = JS.arrayOf(entries[c.idx]["sets"])
        let cfg = WorkoutView.cfg(entries[c.idx])
        let sideName = (c.side ?? row["side"]?.string).map { $0 == "L" ? " · left" : " · right" } ?? ""
        HStack {
          Text("\(Today.exerciseName(entries[c.idx]["id"])) · set \(WorkoutView.number(sets, c.i))\(sideName)")
            .font(.subheadline).foregroundStyle(.secondary).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("panel-title")
          Button(action: close) { Image(systemName: "xmark").frame(width: 44, height: 44).contentShape(Rectangle()) }
            .accessibilityLabel("Close").accessibilityIdentifier("panel-close")
        }
        // The same reference as the set's line, in view while its numbers are typed (the list may be under the keyboard).
        let p = History.previousLabels(store.S, entries[c.idx], active: .object(active), locale: .current).dropFirst(c.i).first ?? nil
        Text("Previous: \(p ?? WorkoutView.dash)")
          .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityLabel("Previous: \(p ?? "none")")
          .accessibilityIdentifier("panel-previous")
        HStack(spacing: 12) {
          ForEach(fields(History.modeOf(cfg), row, c.side, cfg), id: \.key) { f in
            VStack(spacing: 2) {
              // Live: Done closes the panel, and a number still in the field when it was tapped was lost.
              NumberField(value: f.value, unit: f.label, step: f.step, id: "\(f.key)-\(c.idx)-\(c.i)\(c.side.map { "-\($0)" } ?? "")",
                          font: .title2.weight(.semibold).monospacedDigit(), live: true) { v in
                if let s = c.side { store.setSideField(c.idx, c.i, s, f.key, v) } else { store.setField(c.idx, c.i, f.key, v) }
              }
              .id("\(c.idx)-\(c.i)-\(c.side ?? "")-\(f.key)")
              Text(f.label).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
        Button("Done") { store.toggle(c.idx, c.i, side: c.side); close() }
          .buttonStyle(PrimaryButton()).accessibilityIdentifier("panel-done")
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
