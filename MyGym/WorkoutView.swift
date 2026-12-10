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
  /// What the Finish sheet chose, done once it has gone (a save opens the summary, Discard its confirmation).
  @State private var pending: Pending?
  enum Pending: Equatable { case finish(Live.FinishMode, update: Set<String>), discard }
  /// A cover shown or closed without its slide: Finish's card appears in place over the workout.
  static func instantly(_ f: () -> Void) { var t = Transaction(); t.disablesAnimations = true; withTransaction(t, f) }

  var body: some View {
    Group {
      if let a = store.active { session(a) } else {
        // Finished or discarded: the summary (if any) shows over this, then the page closes.
        Color(.systemBackground).accessibilityIdentifier("screen.workout")
      }
    }
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: Binding(get: { store.summary.map(SummaryItem.init) }, set: { if $0 == nil { store.summary = nil; shown = false } })) { item in
      SummaryView(finished: item.finished, unit: store.doc.unit, state: store.finishSave, retry: store.documentUnreadable ? nil : { store.retrySave() }) {
        store.summary = nil; shown = false
      }
      .environment(store)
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
          HStack(spacing: 16) {
            Label { Text(started.formatted(.dateTime.year().month(.abbreviated).day())) } icon: { Image(systemName: "calendar") }
            Label { Text(timerInterval: started...Date.distantFuture, countsDown: false).monospacedDigit() } icon: { Image(systemName: "clock") }
              .accessibilityElement(children: .combine).accessibilityLabel("Elapsed")
          }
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
            if sets.contains(where: { Live.rowLayout(cfg, $0) != .panel }) { SetHeader(unit: Self.unitLabel(cfg, store.doc.unit)) }
            let prevSides = sets.contains(where: { Live.rowLayout(cfg, $0) == .sides })
              ? History.previousSideLabels(store.S, entries[idx], active: .object(a), locale: .current) : []
            ForEach(Array(sets.enumerated()), id: \.offset) { i, row in
              SetLine(idx: idx, i: i, row: row, number: WorkoutModel.setNumber(sets, i), cfg: cfg, previous: i < prev.count ? prev[i] : nil,
                      previousSides: i < prevSides.count ? prevSides[i] : (nil, nil),
                      current: cur?.idx == idx && cur?.i == i, canDelete: Live.canRemoveSet(a, idx, i)) {
                picked = Live.Cursor(idx: idx, i: i, side: WorkoutModel.isSideSet(row) ? (row["sides"]["L"]["done"] == .bool(true) ? "R" : "L") : nil)
              }
            }
            Button { store.addSet(idx) } label: {
              Label("Add Set", systemImage: "plus").font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 8))
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add set, \(Today.exerciseName(entries[idx]["id"]))")
            .accessibilityIdentifier("add-set-\(idx)")
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 4, trailing: 16))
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
    // Rows as tall as their content (44-point targets): the list's own 44-point minimum padded the column names.
    .environment(\.defaultMinListRowHeight, 0)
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
    // Finish: a compact card over the whole workout, its toolbar included (not a full-height list). The choice runs
    // once the card has gone; the first one made is the one run, a second tap while it closes changes nothing.
    .fullScreenCover(isPresented: $confirmFinish, onDismiss: {
      let p = pending
      pending = nil
      switch p {
      case .finish(let mode, let update)?: store.finish(mode, updateRoutines: update)
      case .discard?: confirmDiscard = true
      case nil: break
      }
    }) {
      FinishCard(prompt: Live.finishPrompt(a), preview: RoutineUpdate.preview(store.S, a)) { choice in
        if pending == nil { pending = choice }
        Self.instantly { confirmFinish = false }
      }
      .presentationBackground(.clear)
    }
    // One confirmation for both ways in (the title's menu and Finish). Nothing is saved, nothing else is touched.
    .alert("Discard this workout?", isPresented: $confirmDiscard) {
      Button("Discard workout", role: .destructive) { store.discard(); shown = false }
      Button("Keep working out", role: .cancel) {}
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
        Button("Finish") { Self.instantly { confirmFinish = true } }.buttonStyle(FinishButton()).accessibilityIdentifier("finish")
      }
      // The toolbar's glass capsule drew a second, blurred oval around the green shape: this item has none.
      .sharedBackgroundVisibility(.hidden)
      ToolbarItemGroup(placement: .keyboard) {
        Spacer()
        Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
          .accessibilityIdentifier("keyboard-done")
      }
    }
  }

  static func cfg(_ entry: JSON) -> JSON { var c = JS.objectOf(entry["target"]); c["id"] = entry["id"]; return .object(c) }

  /// The weight column's name: "+kg" added to the body, "−kg" of assistance, "kg ea" per dumbbell, else the unit.
  static func unitLabel(_ cfg: JSON, _ unit: String) -> String {
    if History.isBw(cfg) { return "+\(unit)" }
    if Exercises.isAssisted(cfg) { return "−\(unit)" }
    return Dumbbells.dbLoadOf(cfg["dbLoad"]) == "each" ? "\(unit) ea" : unit
  }
  static let dash = "—"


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
    // Only what the user wrote shows here; why today's numbers are what they are is on the exercise's page (tap the name).
    let more = [entry["note"]?.string].compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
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
      ForEach(more, id: \.self) { line in Text(line).font(.footnote).foregroundStyle(Color(.secondaryLabel)).accessibilityIdentifier("session-note-\(id)") }
    }
    .textCase(nil)
    .padding(.top, 4).padding(.bottom, 0)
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
      .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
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
  /// A per-side set's Previous, side by side (History.previousSideLabels).
  let previousSides: (l: String?, r: String?)
  let current: Bool
  /// Whether Delete would remove it (an exercise keeps one set): no Delete is offered otherwise.
  let canDelete: Bool
  let pick: () -> Void

  /// The Set column is a 44-point target (its number's menu, the whole cell); what shows is a smaller, softly rounded
  /// chip in its middle, so the number weighs no more than the weight and reps beside it.
  static let numberWidth: CGFloat = 44, cellWidth: CGFloat = 64, tickWidth: CGFloat = 44, gap: CGFloat = 8
  /// The number's chip: as tall as a weight or reps cell's paint (34), so a row reads as one line of a table.
  static let chip = CGSize(width: 36, height: 34)
  static func actionName(_ a: Live.SetAction) -> String {
    switch a { case .makeWarmup: "Make warm-up"; case .makeWork: "Count as working set"; case .addDrop: "Add drop" }
  }

  /// A set with effort logged (RIR, RPE, failure) loses it as a warm-up: asked first, the row untouched on Cancel.
  @State private var losing: [String]?
  private func makeWarmup() {
    let lost = History.effortLostAsWarmup(row)
    if lost.isEmpty { store.makeWarmup(idx, i) } else { losing = lost }
  }

  private var badgeCell: some View { badge }

  /// The set's number on its chip: W1, W2 for warm-ups.
  private var badge: some View {
    let warm = WorkoutModel.isWarmupRow(row)
    // The cells' type (body, semibold) and corner, so the number weighs what the weight and reps beside it weigh.
    return Text(number).font(.body.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6)
      .foregroundStyle(warm ? Theme.accent : .primary)
      .padding(.horizontal, 3)
      .frame(minWidth: Self.chip.width, maxWidth: Self.numberWidth - 4, minHeight: Self.chip.height)
      .background(warm ? Theme.accent.opacity(0.14) : Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
      .frame(width: Self.numberWidth, height: 44)
  }

  /// The number, one tap to what this set can do (Live.setActions, the web's set menu): make it a warm-up while
  /// another working set remains, count a warm-up as a working set, add a drop. Only the menu opens: the tick, the
  /// row's editor and the row count stay as they are. A set with nothing to offer (timed, a timed L/R half,
  /// rest-pause) shows its number only.
  @ViewBuilder private func setMenu(_ spoken: String) -> some View {
    let actions = Live.setActions(store.active ?? [:], idx, i)
    let drop = WorkoutModel.isDropSet(row) || WorkoutModel.isDropSet(row["sides"]["L"])
    if actions.isEmpty {
      badgeCell
    } else {
      // The chip is drawn under a clear 44-point Menu, hidden from VoiceOver, which reads the Menu's label.
      badgeCell.accessibilityHidden(true).overlay {
        Menu {
          Section(drop ? "\(spoken) · drop set" : spoken) {
            ForEach(actions, id: \.self) { a in
              Button(Self.actionName(a), systemImage: a == .addDrop ? "arrow.down.right" : a == .makeWarmup ? "sunrise" : "dumbbell") {
                switch a {
                case .makeWarmup: makeWarmup()
                case .makeWork: store.makeWork(idx, i)
                case .addDrop: store.addDrop(idx, i)
                }
              }
            }
          }
        } label: {
          Color.clear.frame(width: Self.numberWidth, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(drop ? "\(spoken), drop set" : spoken)
        .accessibilityHint("Set actions")
        .accessibilityIdentifier("set-kind-\(idx)-\(i)")
      }
    }
  }

  /// One stage of a drop set, under the set or (per side) under its limb: weight and reps typed in place, and − to
  /// remove it (from both limbs: they carry the same stages).
  private func dropLine(_ k: Int, _ d: JSON, _ spoken: String, side: String? = nil) -> some View {
    let tag = side.map { "-\($0)" } ?? ""
    let limb = side.map { $0 == "L" ? ", left" : ", right" } ?? ""
    return HStack(spacing: Self.gap) {
      Image(systemName: "arrow.turn.down.right").font(.footnote).foregroundStyle(.secondary).frame(width: side == nil ? Self.numberWidth : 20).accessibilityHidden(true)
      Text("Drop \(k + 1)").font(.subheadline).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        .accessibilityHidden(true)
      CellField(value: JS.isNullish(d["w"]) ? nil : JS.number(d["w"]), id: "dw-\(idx)-\(i)-\(k)\(tag)",
                label: "\(spoken)\(limb), drop \(k + 1), \(WorkoutView.unitLabel(cfg, store.doc.unit))") { v in
        if let side { store.setSideDropField(idx, i, side, k, "w", v) } else { store.setDropField(idx, i, k, "w", v) }
      }
        .frame(width: dynamicType.isAccessibilitySize ? nil : Self.cellWidth)
      CellField(value: JS.isNullish(d["r"]) ? nil : JS.number(d["r"]), id: "dr-\(idx)-\(i)-\(k)\(tag)",
                label: "\(spoken)\(limb), drop \(k + 1), reps") { v in
        if let side { store.setSideDropField(idx, i, side, k, "r", v) } else { store.setDropField(idx, i, k, "r", v) }
      }
        .frame(width: dynamicType.isAccessibilitySize ? nil : Self.cellWidth)
      Button { store.removeDropStage(idx, i, k) } label: {
        Image(systemName: "minus.circle").foregroundStyle(.secondary).frame(width: Self.tickWidth, height: 44).contentShape(Rectangle())
      }
      .buttonStyle(.borderless)
      .accessibilityLabel(side == nil ? "Remove drop \(k + 1)" : "Remove drop \(k + 1) from both sides")
      .accessibilityIdentifier("drop-remove-\(idx)-\(i)-\(k)\(tag)")
    }
  }

  private func addDropButton(_ spoken: String) -> some View {
    Button { store.addDrop(idx, i) } label: {
      Label("Add drop", systemImage: "plus").font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
    }
    .buttonStyle(.borderless)
    .accessibilityLabel("Add a drop, \(spoken)").accessibilityIdentifier("add-drop-\(idx)-\(i)")
  }

  /// One side of a per-side set: its Previous, weight and reps typed in place, its own tick.
  private func sideLine(_ s: String, _ spoken: String) -> some View {
    let side = row["sides"][s]
    let name = s == "L" ? "left" : "right"
    let prev = s == "L" ? previousSides.l : previousSides.r
    let unit = WorkoutView.unitLabel(cfg, store.doc.unit)
    return HStack(spacing: Self.gap) {
      Text(prev ?? WorkoutView.dash)
        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(prev ?? "none").accessibilityIdentifier("prev-\(idx)-\(i)-\(s)")
      CellField(value: JS.isNullish(side["w"]) ? nil : JS.number(side["w"]), id: "w-\(idx)-\(i)-\(s)",
                label: "\(spoken), \(name), \(unit)") { store.setSideField(idx, i, s, "w", $0) }
        .frame(width: dynamicType.isAccessibilitySize ? nil : Self.cellWidth)
      CellField(value: JS.isNullish(side["r"]) ? nil : JS.number(side["r"]), id: "r-\(idx)-\(i)-\(s)",
                label: "\(spoken), \(name), reps") { store.setSideField(idx, i, s, "r", $0) }
        .frame(width: dynamicType.isAccessibilitySize ? nil : Self.cellWidth)
      Tick(done: side["done"] == .bool(true), side: s, label: spoken, id: "tick-\(idx)-\(i)-\(s)") { store.toggle(idx, i, side: s) }
    }
  }

  var body: some View {
    let done = JS.truthy(row["done"])
    let warm = WorkoutModel.isWarmupRow(row)
    let layout = Live.rowLayout(cfg, row)
    let inline = layout == .single
    let spoken = warm ? "Warm-up \(number.dropFirst())" : "Set \(number)"
    let prevText = Text(previous ?? WorkoutView.dash)
      .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.6)
    let lead = HStack(spacing: SetLine.gap) {
      badgeCell
      prevText.frame(maxWidth: .infinity)
    }
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(spoken), previous \(previous ?? "none"), \(Labels.setLabel(cfg["id"], row, cfg, speedUnit: Labels.speedUnitOf(store.S)))")
    .accessibilityIdentifier("set-\(idx)-\(i)")
    // A set typed in its row: the number is its own control (the menu); Previous carries the row's name for VoiceOver.
    let typedLead = HStack(spacing: SetLine.gap) {
      setMenu(spoken)
      ZStack { Color.clear; prevText }.frame(maxWidth: .infinity, minHeight: 26)   // a whole-column element, as before
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(spoken), previous \(previous ?? "none")")
        .accessibilityIdentifier("set-\(idx)-\(i)")
    }
    let cells = HStack(spacing: Self.gap) {
      CellField(value: JS.isNullish(row["w"]) ? nil : JS.number(row["w"]), id: "w-\(idx)-\(i)",
                label: "\(spoken), \(WorkoutView.unitLabel(cfg, store.doc.unit))") { store.setField(idx, i, "w", $0) }
        .frame(width: dynamicType.isAccessibilitySize ? nil : Self.cellWidth)
      CellField(value: JS.isNullish(row["r"]) ? nil : JS.number(row["r"]), id: "r-\(idx)-\(i)", label: "\(spoken), reps") { store.setField(idx, i, "r", $0) }
        .frame(width: dynamicType.isAccessibilitySize ? nil : Self.cellWidth)
      Tick(done: done, side: nil, label: spoken, id: "tick-\(idx)-\(i)") { store.toggle(idx, i) }
    }

    Group {
      if layout == .sides {
        // One numbered set, an L line and an R line: each side's Previous, weight, reps and tick.
        HStack(alignment: .top, spacing: Self.gap) {
          setMenu(spoken)
          VStack(spacing: 0) {
            // Each limb, then its own drop stages under it.
            ForEach(["L", "R"], id: \.self) { s in
              sideLine(s, spoken)
              ForEach(Array(WorkoutModel.dropsOf(row["sides"][s]).enumerated()), id: \.offset) { k, d in dropLine(k, d, spoken, side: s) }
            }
            if !WorkoutModel.dropsOf(row["sides"]["L"]).isEmpty { addDropButton(spoken) }
          }
          .accessibilityElement(children: .contain)
          .accessibilityLabel(spoken).accessibilityIdentifier("set-\(idx)-\(i)")
        }
      } else if layout == .drops {
        VStack(spacing: 0) {
          HStack(spacing: Self.gap) { typedLead; cells }
          ForEach(Array(WorkoutModel.dropsOf(row).enumerated()), id: \.offset) { k, d in dropLine(k, d, spoken) }
          addDropButton(spoken)
        }
      } else if inline {
        if dynamicType.isAccessibilitySize {
          VStack(alignment: .leading, spacing: 6) { typedLead; cells }
        } else {
          HStack(spacing: Self.gap) { typedLead; cells }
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
    .listRowBackground(done ? Color.green.opacity(0.16) : current ? Color(.secondarySystemFill) : Color.clear)
    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    .listRowSeparator(.hidden)
    .swipeActions {
      if canDelete { Button("Delete", role: .destructive) { store.removeSet(idx, i) }.accessibilityIdentifier("delete-set-\(idx)-\(i)") }
      Button("Copy") { store.copySet(idx, i) }.tint(.gray)
    }
    .alert("Make it a warm-up?", isPresented: Binding(get: { losing != nil }, set: { if !$0 { losing = nil } })) {
      Button("Make warm-up", role: .destructive) { store.makeWarmup(idx, i); losing = nil }.accessibilityIdentifier("warmup-confirm")
      Button("Cancel", role: .cancel) { losing = nil }
    } message: {
      Text("Warm-ups carry no effort: \((losing ?? []).joined(separator: ", ")) will be removed, and stay removed if you count it as a working set again.")
    }
    .contextMenu {
      Button("Copy set") { store.copySet(idx, i) }
      // The same actions as the number's menu (Live.setActions): never a timed set or the last working set.
      let actions = Live.setActions(store.active ?? [:], idx, i)
      if actions.contains(.makeWork) { Button("Count as working set") { store.makeWork(idx, i) } }
      if actions.contains(.makeWarmup) { Button("Make warm-up") { makeWarmup() } }
      if actions.contains(.addDrop) { Button("Add drop") { store.addDrop(idx, i) } }
      if canDelete { Button("Delete set", role: .destructive) { store.removeSet(idx, i) } }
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
    // The field itself is 44 points tall (what a tap hits); the paint is a separate layer behind it, 34 points tall, so
    // rows read as a table. Painting the field itself shrank its frame and its tap area to the paint (iOS 27).
    ZStack {
      RoundedRectangle(cornerRadius: 7).fill(Color(.tertiarySystemFill))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(focused ? Theme.accent : .clear, lineWidth: 1.5))
        .padding(.vertical, 5)
        .accessibilityHidden(true)
      TextField("", text: $text, prompt: Text(shown).foregroundStyle(.secondary))
      .keyboardType(.decimalPad)
      .multilineTextAlignment(.center)
      .font(.body.weight(.semibold).monospacedDigit())
      .lineLimit(1).minimumScaleFactor(0.6)
      .focused($focused)
      .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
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
    .contentShape(Rectangle())
    .onTapGesture { focused = true }
  }

  private var shown: String { value.map { Labels.local($0, .current) } ?? "" }
}

/// Done: a filled green square with a check. Open: an empty outlined square (the check appears only when done), so
/// the two differ in shape, not only in colour. "L"/"R" inside for a side.
private struct Tick: View {
  let done: Bool
  let side: String?
  let label: String
  let id: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      ZStack {
        if done { RoundedRectangle(cornerRadius: 7).fill(Theme.go) }
        else { RoundedRectangle(cornerRadius: 7).strokeBorder(Color(.tertiaryLabel), lineWidth: 1.5) }
        if let side { Text(side).font(.subheadline.weight(.bold)).foregroundStyle(done ? Theme.onGo : .secondary) }
        else if done { Image(systemName: "checkmark").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.onGo) }
      }
      .frame(width: 34, height: 34)
      .frame(width: SetLine.tickWidth, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .accessibilityLabel([label, side.map { $0 == "L" ? "left" : "right" }].compactMap { $0 }.joined(separator: ", "))
    .accessibilityValue(done ? "Done" : "Not done")   // the state is the value: no Selected trait (it was on open sets too)
    .accessibilityIdentifier(id)
  }
}

/// The toolbar's Finish: a filled green word, set apart from the orange of the exercises.
struct FinishButton: ButtonStyle {
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.headline).foregroundStyle(Theme.onGo).lineLimit(1).fixedSize()   // one word, one line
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
          Text("\(Today.exerciseName(entries[c.idx]["id"])) · set \(WorkoutModel.setNumber(sets, c.i))\(sideName)")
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
      let left = rest.left(at: ctx.date)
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

/// After Finish: whether the workout is on this phone yet (Saving…, Saved, or Not saved with Try again), then the
/// workout as History shows it (its card: name, day, time, volume, records, each exercise's best set), a tap opening
/// its sets, and its records a tap away. The stars and the success buzz come once, only after the write holding it has
/// succeeded; until then the workout is kept in memory (and in History), and a failed write can be tried again.
private struct SummaryView: View {
  @Environment(GymStore.self) private var store
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  let finished: Live.Finished
  let unit: String
  let state: GymStore.SaveState?
  let retry: (() -> Void)?
  let done: () -> Void
  @State private var celebrated = false
  @State private var lit = false

  var body: some View {
    let w = JSON.object(finished.workout)
    let key = Sync.workoutKey(w)
    let completed = JS.arrayOf(w["entries"]).contains { e in JS.arrayOf(e["sets"]).contains { !WorkoutModel.isWarmupRow($0) && WorkoutModel.hasCompletedWork($0) } }
    let records = JS.arrayOf(w["prs"]).count + finished.e1prs.count
    NavigationStack {
      ScrollView {
        VStack(spacing: 16) {
          if state == .saved { stars }
          VStack(spacing: 4) {
            Text(Self.title(state)).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader).accessibilityIdentifier("summary-state")
            Text(Self.line(state, completed: completed)).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
          }
          if state == .failed {
            VStack(spacing: 8) {
              Text("Not saved on this phone yet: it could not write the file. The workout is kept while the app stays open.")
                .foregroundStyle(Color(.systemRed)).accessibilityIdentifier("summary-not-saved")
              if let retry { Button("Try again", action: retry).buttonStyle(SecondaryButton()).accessibilityIdentifier("summary-retry") }
            }
          }
          // The workout's card, History's own: a tap opens its sets.
          NavigationLink { WorkoutDetail(key: key, canDelete: false) } label: { WorkoutCard(w: w).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .disabled(!store.doc.workouts.contains { Sync.workoutKey($0) == key })
            .accessibilityHint("Shows every set")
            .accessibilityIdentifier("summary-card")
          // The exact volume as logged (the card rounds it to tonnes past 1000) and the session's time and sets.
          HStack(spacing: 6) {
            Text("Volume \(Today.num(JS.number(w["vol"]))) \(unit)").accessibilityIdentifier("summary-volume")
            Text("·").accessibilityHidden(true)
            Text(Today.sessionLine(w)).accessibilityIdentifier("summary-line")
          }
          .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
          if records > 0 {
            NavigationLink { SummaryRecords(w: w, e1prs: finished.e1prs, unit: unit) } label: {
              HStack {
                RecordsBadge(count: records)
                Spacer()
                Text("See records").font(.subheadline.weight(.semibold))
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
              }
              .padding(14).frame(minHeight: 44)
              .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("summary-records")
          }
        }
        .padding(16)
      }
      .navigationBarTitleDisplayMode(.inline)
      .safeAreaInset(edge: .bottom) {
        Button("Done", action: done).buttonStyle(PrimaryButton()).accessibilityIdentifier("summary-done").padding()
      }
    }
    .onChange(of: state, initial: true) { _, s in
      guard s == .saved, !celebrated else { return }
      celebrated = true
      UINotificationFeedbackGenerator().notificationOccurred(.success)
      if reduceMotion { lit = true } else { withAnimation(.spring(duration: 0.5, bounce: 0.4)) { lit = true } }
    }
    .accessibilityElement(children: .contain)  // a container: its own id must not replace the buttons' ids
    .accessibilityIdentifier("summary")
  }

  /// Three stars, the middle one larger, in the accent: restrained, and still with Reduce Motion (no bounce).
  private var stars: some View {
    HStack(alignment: .bottom, spacing: 10) {
      ForEach([0, 1, 2], id: \.self) { k in
        Image(systemName: "star.fill").font(k == 1 ? .largeTitle : .title2).foregroundStyle(Theme.accent)
          .scaleEffect(lit ? 1 : 0.6).opacity(lit ? 1 : 0)
      }
    }
    .padding(.top, 8)
    .accessibilityHidden(true)
  }

  static func title(_ s: GymStore.SaveState?) -> String {
    switch s {
    case .saved?: "Saved"
    case .failed?: "Not saved"
    case .demo?: "Finished (demo, not saved)"
    case .pending?, nil: "Saving…"
    }
  }
  static func line(_ s: GymStore.SaveState?, completed: Bool) -> String {
    switch s {
    case .saved?: completed ? "Workout complete. Nice work." : "Saved, with no sets completed."
    case .failed?: "Try again below."
    case .demo?: "Demo data is not kept."
    case .pending?, nil: "Writing it to this phone."
    }
  }
}

/// The records a just-saved workout set: its PRs (History's) and any estimated 1RM records, each with its load.
private struct SummaryRecords: View {
  let w: JSON
  let e1prs: [Obj]
  let unit: String
  var body: some View {
    List {
      if !JS.arrayOf(w["prs"]).isEmpty { Section("Heaviest weight") { EarnedRecords(w: w) } }
      if !e1prs.isEmpty {
        Section("Estimated 1RM") {
          ForEach(Array(e1prs.enumerated()), id: \.offset) { _, r in
            HStack(spacing: 10) {
              Image(systemName: "trophy.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
              Text(Today.exerciseName(r["id"])).frame(maxWidth: .infinity, alignment: .leading)
              Text("\(Today.num(JS.number(r["est"]))) \(unit)").monospacedDigit().foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
          }
        }
      }
    }
    .navigationTitle("Records")
    .accessibilityIdentifier("screen.records")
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

/// Finish, as a compact card centred over the workout: the save choices that apply, then (only when the workout
/// changed a routine's structure) an optional second step to update those routines, each off until switched on,
/// "Keep original" a tap. Continue workout goes back; Discard asks once more. At large text the card scrolls inside
/// the screen and VoiceOver stays in it.
private struct FinishCard: View {
  let prompt: Live.FinishPrompt
  let preview: RoutineUpdate.Preview
  let choose: (WorkoutView.Pending?) -> Void
  /// The save chosen, waiting for the routine step (nil: still choosing how to save).
  @State private var chosen: Live.FinishMode?
  /// The routines chosen for an update, by id: each its own switch, all off to begin with.
  @State private var update: Set<String> = []

  private static func label(_ c: Live.FinishChoice) -> String {
    switch c {
    case .save: "Save"
    case .asLogged: "Finish as logged"
    case .tickAll: "Mark all sets done and finish"
    case .dropUnfinished: "Save completed sets only"
    }
  }
  private static func id(_ c: Live.FinishChoice) -> String {
    switch c {
    case .save: "finish-save"
    case .asLogged: "finish-as-logged"
    case .tickAll: "finish-tick-all"
    case .dropUnfinished: "finish-completed-only"
    }
  }
  private static func mode(_ c: Live.FinishChoice) -> Live.FinishMode {
    switch c {
    case .save, .asLogged: .asLogged
    case .tickAll: .tickAll
    case .dropUnfinished: .dropUnfinished
    }
  }

  var body: some View {
    ZStack {
      // The workout stays visible, dimmed; a tap outside is "Continue workout".
      Color.black.opacity(0.5).ignoresSafeArea()
        .onTapGesture { choose(nil) }
        .accessibilityHidden(true)
      ViewThatFits(in: .vertical) {
        content
        ScrollView { content }.scrollBounceBehavior(.basedOnSize)
      }
      .frame(maxWidth: 380)
      // Raised: white in light mode, the elevated grey in dark (black on the black workout lost its edges).
      .background(Color(UIColor { $0.userInterfaceStyle == .dark ? .secondarySystemBackground : .systemBackground }),
                  in: RoundedRectangle(cornerRadius: 22, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color(.separator), lineWidth: 0.5))
      .shadow(color: .black.opacity(0.2), radius: 24, y: 8)
      .padding(.horizontal, 20).padding(.vertical, 40)
      .accessibilityElement(children: .contain)
      .accessibilityAddTraits(.isModal)   // VoiceOver stays in the card
      .accessibilityIdentifier("finish-sheet")
    }
  }

  private var content: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let chosen { routineStep(chosen) } else { saveStep }
    }
    .padding(20)
  }

  @ViewBuilder private var saveStep: some View {
    Text(prompt.title).font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
    if !prompt.message.isEmpty { Text(prompt.message).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
    ForEach(Array(prompt.choices.enumerated()), id: \.offset) { k, c in
      Button(Self.label(c)) {
        let m = Self.mode(c)
        if preview.changes.isEmpty { choose(.finish(m, update: [])) } else { chosen = m }
      }
      .modifier(ChoiceStyle(primary: k == 0))
      .accessibilityIdentifier(Self.id(c))
    }
    if !preview.stale.isEmpty {
      Text("\(preview.stale.joined(separator: " and ")) changed since you started, so it stays as it is.")
        .font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
    Divider()
    Button { choose(nil) } label: { Text("Continue workout").frame(maxWidth: .infinity, minHeight: 44) }
      .accessibilityIdentifier("finish-cancel")
    Button(role: .destructive) { choose(.discard) } label: {
      Label("Discard workout", systemImage: "trash").frame(maxWidth: .infinity, minHeight: 44)
    }
    .foregroundStyle(Color(.systemRed))
    .accessibilityIdentifier("finish-discard")
  }

  /// The workout changed a routine's structure: update it, or keep it as it is. Weights and reps never go back.
  @ViewBuilder private func routineStep(_ m: Live.FinishMode) -> some View {
    Text(preview.changes.count == 1 ? "Update the routine?" : "Update the routines?").font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader)
    Text("This workout changed how a routine is built. Switch on the ones to change; weights, reps and ticks stay in this workout only.")
      .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    ForEach(Array(preview.changes.enumerated()), id: \.offset) { k, c in
      let rid = JS.string(c.rid)
      VStack(alignment: .leading, spacing: 4) {
        Toggle(isOn: Binding(get: { update.contains(rid) }, set: { if $0 { update.insert(rid) } else { update.remove(rid) } })) {
          Text(c.name).font(.headline)
        }
        .frame(minHeight: 44)
        .accessibilityIdentifier(preview.changes.count == 1 ? "finish-update" : "finish-update-\(k)")
        VStack(alignment: .leading, spacing: 2) {
          ForEach(c.lines, id: \.self) { Text($0).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("finish-preview-\(k)")
      }
      .padding(12)
      .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
    Button(update.isEmpty ? "Save, keep the original" : "Save and update") { choose(.finish(m, update: update)) }
      .modifier(ChoiceStyle(primary: true))
      .accessibilityIdentifier("finish-confirm")
    Button { chosen = nil; update = [] } label: { Text("Back").frame(maxWidth: .infinity, minHeight: 44) }
      .accessibilityIdentifier("finish-back")
  }
}

/// A Finish choice: the first one filled with the accent, the rest quiet, every one full width and 44 points or more.
private struct ChoiceStyle: ViewModifier {
  let primary: Bool
  func body(content: Content) -> some View {
    if primary { content.buttonStyle(PrimaryButton()) } else { content.buttonStyle(SecondaryButton()) }
  }
}
