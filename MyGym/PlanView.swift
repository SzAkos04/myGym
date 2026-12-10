import SwiftUI

/// The Plan tab: how you train (on weekdays, or routines in a loop), what each weekday or the loop holds, and the
/// routines. The loop shown is the live pass when there is one (its order and states are the truth; Plan.jsx liveQ),
/// else the saved loop. A coach's pass is read-only here until it is adopted, which asks first.
struct PlanView: View {
  @Environment(GymStore.self) private var store
  @State private var day: Int?
  @State private var newRoutine: String?
  @State private var deleting: JSON?
  /// A routine just created opens in the editor, wherever the list put it.
  @State private var opened: String?
  @State private var editingLoop = false
  @State private var confirmWeek = false
  /// The coach's pass as it was when "Use this rotation" was tapped (Sync.passIdentity): what the confirmation adopts.
  @State private var adopting: JSON?
  /// It changed before the confirmation: nothing was adopted.
  @State private var passChanged = false

  static let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

  var body: some View {
    let mode = Rotation.scheduleModeOf(store.S)
    let owner = Rotation.ownership(store.S)
    List {
      Section {
        if owner == .external {
          // A coach's pass is not this app's to switch off: text, not a control.
          LabeledContent("Schedule", value: "Cyclic · Externally managed").accessibilityIdentifier("plan-mode-locked")
        } else {
          // One labeled menu, the whole row its button: the current mode on it, both modes inside with it checked
          // (replaces the segmented picker).
          Menu {
            Picker("Schedule", selection: Binding(get: { mode }, set: { setMode($0) })) {
              Text("Weekly").tag("week")
              Text("Cyclic").tag("rotation")
            }
            .pickerStyle(.inline)
          } label: {
            HStack(spacing: 4) {
              Text("Schedule").foregroundStyle(Color.primary)
              Spacer()
              Text(mode == "rotation" ? "Cyclic" : "Weekly")
              Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold))
            }
            .foregroundStyle(Theme.accent).contentShape(Rectangle())
          }
          .accessibilityLabel("Schedule, \(mode == "rotation" ? "Cyclic" : "Weekly")")
          .accessibilityIdentifier("plan-mode")
        }
        // Every routine, one tap away whatever the schedule's length: editing a routine is there, not in the schedule.
        HStack {
          NavigationLink { RoutinesList() } label: {
            LabeledContent("My routines", value: "\(store.routines.count)")
          }
          .accessibilityIdentifier("my-routines")
          Button { newRoutine = "" } label: { Image(systemName: "plus").font(.body.weight(.semibold)).frame(width: 44, height: 44).contentShape(Rectangle()) }
            .buttonStyle(.borderless).foregroundStyle(Theme.accent)
            .accessibilityLabel("New routine").accessibilityIdentifier("new-routine")
        }
        // The + is the row's own height (44): no list insets stacked on top of it.
        .listRowInsets(EdgeInsets(top: 0, leading: 20, bottom: 0, trailing: 8))
      }
      if Rotation.queueRecovery(store.S) {
        Section {
          Text("This rotation couldn’t be read. Another device may have written it.").font(.subheadline).foregroundStyle(.secondary)
          Button("Discard it", role: .destructive) { store.apply([op("discard", pass: store.doc.raw["queue"])]) }.accessibilityIdentifier("discard-queue")
        }
      }
      if mode == "rotation" { loop(owner) } else { week(Plan.order(store.S)) }
    }
    .listStyle(.plain)
    .environment(\.editMode, .constant(editingLoop && owner != .external ? .active : .inactive))
    .modifier(PlanChrome(day: $day, newRoutine: $newRoutine, deleting: $deleting, opened: $opened))
    .alert("The coach's week changed", isPresented: $passChanged) {
      Button("OK", role: .cancel) {}
    } message: { Text("A newer week arrived while you were deciding, so nothing was adopted. Look at it and choose again.") }
    .alert("Back to a fixed week?", isPresented: $confirmWeek) {
      Button("Use Fixed Week") { store.apply([op("fixedWeek")]) }
      Button("Cancel", role: .cancel) {}
    } message: { Text("The loop stops. Your weekdays stay as they are, and the loop is saved for later.") }
    .alert("Use this rotation?", isPresented: Binding(get: { adopting != nil }, set: { if !$0 { adopting = nil } })) {
      // The pass shown when "Use this rotation" was tapped: a newer week arriving meanwhile is not adopted by it.
      Button("Use this rotation") {
        if let shown = adopting {
          store.apply([op("save", ids: JS.arrayOf(shown["ids"]), label: .string(""), adopt: true, pass: shown)])
          if Rotation.ownership(store.S) == .external { passChanged = true }
        }
        adopting = nil
      }
        .accessibilityIdentifier("adopt-confirm")
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Your coach gives up control of this week: myGym owns the queue from here on and repeats these sessions by itself once they are all done. A new week from the coach’s app would replace this rotation."
           + (Rotation.adoptionReplacesOwn(store.S) ? " Your own loop gets replaced." : ""))
    }
  }

  /// One rotation operation, replayed here and queued for the server (Sync.rotationOp).
  private func op(_ action: String, ids: [JSON]? = nil, label: JSON? = nil, adopt: Bool = false, pass: JSON? = nil) -> JSON {
    Sync.rotationOp(action, ids: ids, label: label, today: Dates.todayISO(), now: Date().timeIntervalSince1970 * 1000, newId: Plan.uid(), adopt: adopt, pass: pass)
  }

  /// Weekly or cyclic. Leaving a running loop asks first (its progress goes; the loop and the weekdays stay).
  private func setMode(_ m: String) {
    guard m != Rotation.scheduleModeOf(store.S) else { return }
    if m == "week" && Rotation.ownership(store.S) == .managed { confirmWeek = true; return }
    store.apply([op(m == "rotation" ? "choose" : "fixedWeek")])
  }

  /// Every edit is the save (Plan.jsx setSeq): by routine id, so progress already logged survives a reorder. Taking
  /// out the last routine keeps Cyclic chosen with an empty loop.
  private func setLoop(_ ids: [JSON]) {
    let label: JSON = Rotation.queueOf(store.S)?["label"].flatMap { JS.truthy($0) ? $0 : nil } ?? store.S["rotation"]["label"] ?? .string("")
    store.apply([ids.isEmpty ? op("empty") : op("save", ids: ids, label: label)])
  }

  private func name(_ id: JSON) -> String { store.routines.first { $0["id"] == id }.map { JS.string($0["name"]) } ?? JS.string(id) }

  @ViewBuilder private func loop(_ owner: Rotation.Ownership) -> some View {
    let today = Dates.todayISO()
    let ids = Rotation.loopIds(store.S)
    let v = Rotation.queueView(store.S, today)
    let done = v.map { $0.items.count - $0.remaining.count } ?? 0
    let external = owner == .external
    Section {
      if ids.isEmpty {
        Text("No rotation yet. Add routines in the order you want to train them. The first one you haven’t logged stays up next.")
          .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("loop-empty")
      }
      ForEach(Array(ids.enumerated()), id: \.element) { k, id in
        let item = v?.items.dropFirst(k).first
        HStack(spacing: 12) {
          Group {
            if item?.state == "done" { Image(systemName: "checkmark").font(.subheadline.weight(.bold)) }
            else { Text("\(k + 1)").font(.subheadline.weight(.semibold).monospacedDigit()) }
          }
          .foregroundStyle(item?.state == "next" ? Theme.onAccent : item?.state == "done" ? Color.secondary : Color.primary)
          .frame(width: 28, height: 28)
          .background(item?.state == "next" ? Theme.accent : Color(.tertiarySystemFill), in: Circle())
          .accessibilityHidden(true)
          // Name and state as one element; the row's edit controls (Remove, Reorder) stay their own.
          VStack(alignment: .leading, spacing: 2) {
            Text(name(id))
            Text(stateWord(item, id)).font(.subheadline).foregroundStyle(item?.state == "next" ? Theme.accent : .secondary)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .accessibilityElement(children: .combine)
          .accessibilityLabel("\(k + 1), \(name(id)), \(stateWord(item, id))")
          .accessibilityIdentifier("loop-\(k)")
        }
        .frame(minHeight: 44)
        .deleteDisabled(external)
        .moveDisabled(external)
      }
      .onMove { from, to in var o = ids; o.move(fromOffsets: from, toOffset: to); setLoop(o) }
      .onDelete { at in var o = ids; o.remove(atOffsets: at); setLoop(o) }
    } header: {
      // The round and the loop as one group: its name, how far this round is, Edit and Add. "Up next" is the row's.
      HStack(spacing: 8) {
        VStack(alignment: .leading, spacing: 0) {
          Text(v == nil ? "The loop" : "This round").font(.headline).foregroundStyle(Color(.label))
          if let v, !ids.isEmpty {
            Text(v.waiting ? "Next round starts \(TodayView.shortDay(v.startsOn))" : "\(done) of \(v.items.count) done")
              .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
          }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(roundLabel(v, ids: ids, done: done))
        .accessibilityIdentifier("this-round")
        if external {
          Text("Externally managed").font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 3)
            .background(Color(.tertiarySystemFill), in: Capsule()).accessibilityIdentifier("external-tag")
        }
        Spacer()
        if !external {
          // Edit and Add beside the list they change.
          if !ids.isEmpty {
            Button(editingLoop ? "Done" : "Edit") { editingLoop.toggle() }.font(.subheadline.weight(.semibold))
              .frame(minWidth: 44, minHeight: 44).accessibilityIdentifier("loop-edit")
          }
          let rest = store.routines.filter { r in !ids.contains(r["id"] ?? .null) }
          Menu {
            ForEach(Array(rest.enumerated()), id: \.offset) { _, r in
              Button(JS.string(r["name"])) { setLoop(ids + [r["id"] ?? .null]) }
            }
          } label: { Label("Add", systemImage: "plus").font(.subheadline.weight(.semibold)).frame(minHeight: 44) }
          .disabled(rest.isEmpty)
          .accessibilityIdentifier("loop-add")
        }
      }
      .textCase(nil)
      .foregroundStyle(Theme.accent)
    } footer: {
      if !ids.isEmpty {
        Text(external ? "" : editingLoop ? "Drag to reorder. Tap the minus to take one out." : "Trained out of order? Just pick another routine on Start Workout.")
          .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("loop-footer")
      }
    }
    Section {
      if external {
        Button("Use this rotation") { adopting = Sync.passIdentity(store.S) }.foregroundStyle(Theme.accent).accessibilityIdentifier("adopt")
      } else if v != nil {
        // Throws this round away and starts the saved loop again today.
        Button("Start the loop over") { store.apply([op("newPass")]) }.foregroundStyle(Theme.accent).accessibilityIdentifier("loop-restart")
      } else if !Rotation.queueRecovery(store.S) && !ids.isEmpty {
        Button("Start the loop") { store.apply([op("choose")]) }.foregroundStyle(Theme.accent).accessibilityIdentifier("loop-start")
      }
    }
    // The weekdays that add a routine the loop does not have ride along beside it (effectiveRoutineIds).
    let extra = Plan.order(store.S).filter { wd in Plan.routineIds(store.S, wd).contains { !ids.contains($0) } }
    if !extra.isEmpty { week(extra, title: "Also on fixed days") }
  }

  /// The group's spoken summary: "This round, 2 of 8 done, up next Push Day" (or when the next one starts).
  private func roundLabel(_ v: Rotation.View?, ids: [JSON], done: Int) -> String {
    guard let v, !ids.isEmpty else { return "The loop" }
    if v.waiting { return "This round, next round starts \(TodayView.shortDay(v.startsOn))" }
    let next = v.items.first { $0.state == "next" }.map { ", up next \($0.name)" } ?? ""
    return "This round, \(done) of \(v.items.count) done\(next)"
  }

  private func stateWord(_ item: Rotation.Item?, _ id: JSON) -> String {
    guard let item else { return "\(JS.arrayOf(store.routines.first { $0["id"] == id }?["ex"]).count) exercises" }
    return item.state == "pinned" ? TodayView.shortDay(item.on ?? "") : ["done": "Done", "next": "Up next", "later": "Later"][item.state] ?? ""
  }

  private func week(_ days: [Int], title: String = "Week") -> some View {
      Section(title) {
        ForEach(days, id: \.self) { wd in
          Button { day = wd } label: {
            HStack {
              Text(Self.dayNames[wd]).foregroundStyle(.primary)
              Spacer()
              let names = Plan.routineIds(store.S, wd).compactMap { id in store.routines.first { $0["id"] == id } }.map { JS.string($0["name"]) }
              Text(names.isEmpty ? "Rest" : names.joined(separator: " + ")).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
          }
          .buttonStyle(.plain)   // a List tints a button's label: the day names would all read as links
          .accessibilityIdentifier("day-\(wd)")
        }
      }
  }
}

/// The Plan tab's sheets and alerts.
private struct PlanChrome: ViewModifier {
  @Binding var day: Int?
  @Binding var newRoutine: String?
  @Binding var deleting: JSON?
  @Binding var opened: String?

  func body(content: Content) -> some View {
    content
    .accessibilityIdentifier("screen.plan")
    .navigationTitle("Plan")
    .sheet(item: Binding(get: { day.map(DayItem.init) }, set: { day = $0?.wd })) { item in DaySheet(wd: item.wd) }
    .modifier(RoutineActions(newRoutine: $newRoutine, deleting: $deleting, opened: $opened))
  }
}

/// New routine (named, then opened in the editor) and Delete routine (asks first): on Plan and on My routines.
struct RoutineActions: ViewModifier {
  @Environment(GymStore.self) private var store
  @Binding var newRoutine: String?
  @Binding var deleting: JSON?
  @Binding var opened: String?

  func body(content: Content) -> some View {
    content
    .navigationDestination(item: $opened) { RoutineEditor(id: $0) }
    .alert("New routine", isPresented: Binding(get: { newRoutine != nil }, set: { if !$0 { newRoutine = nil } })) {
      TextField("Name", text: Binding(get: { newRoutine ?? "" }, set: { newRoutine = $0 })).accessibilityIdentifier("new-routine-name")
      Button("Create") {
        let name = (newRoutine ?? "").trimmingCharacters(in: .whitespaces)
        let id = Plan.uid()
        store.apply([Sync.upsertOp("routines", .object(["id": .string(id), "name": .string(name.isEmpty ? "Routine" : name), "ex": .array([])]))])
        opened = id
      }
      Button("Cancel", role: .cancel) {}
    }
    .alert("Delete this routine?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
      Button("Delete", role: .destructive) { if let id = deleting { store.apply(Plan.deleteRoutineOps(store.S, JS.string(id))) } }
      Button("Cancel", role: .cancel) {}
    } message: { Text("It comes off every day of the week it is on; a day it had to itself becomes a rest day. Workouts you logged with it stay.") }
  }
}

/// Every routine, from Plan's "My routines": a tap edits one (starting one is on Workout), swipe to delete, + makes one.
struct RoutinesList: View {
  @Environment(GymStore.self) private var store
  @State private var newRoutine: String?
  @State private var deleting: JSON?
  @State private var opened: String?

  var body: some View {
    List {
      if store.routines.isEmpty {
        Text("No routines yet. Make one with +.").foregroundStyle(.secondary)
      }
      ForEach(Array(store.routines.enumerated()), id: \.offset) { _, r in
        NavigationLink { RoutineEditor(id: JS.string(r["id"])) } label: {
          VStack(alignment: .leading, spacing: 2) {
            Text(JS.string(r["name"]))
            Text(Labels.count(JS.arrayOf(r["ex"]).count, "exercise", "exercises")).font(.subheadline).foregroundStyle(.secondary)
          }
        }
        .accessibilityIdentifier("routine-\(JS.string(r["id"]))")
        .swipeActions { Button("Delete", role: .destructive) { deleting = r["id"] } }
      }
    }
    .listStyle(.plain)
    .navigationTitle("My routines")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button { newRoutine = "" } label: { Image(systemName: "plus") }
          .accessibilityLabel("New routine").accessibilityIdentifier("new-routine-list")
      }
    }
    .accessibilityIdentifier("screen.routines")
    .modifier(RoutineActions(newRoutine: $newRoutine, deleting: $deleting, opened: $opened))
  }
}

private struct DayItem: Identifiable { let wd: Int; var id: Int { wd } }

/// Which routines a weekday holds: none is a rest day, several make a combined session.
private struct DaySheet: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let wd: Int

  var body: some View {
    let on = Plan.routineIds(store.S, wd)
    NavigationStack {
      List {
        Section {
          ForEach(Array(store.routines.enumerated()), id: \.offset) { _, r in
            let id = r["id"] ?? .null
            Button {
              let next = on.contains(id) ? on.filter { $0 != id } : on + [id]
              store.apply(Plan.setDayOps(wd, next))
            } label: {
              HStack {
                Text(JS.string(r["name"])).foregroundStyle(.primary)
                Spacer()
                if on.contains(id) { Image(systemName: "checkmark").foregroundStyle(.primary).accessibilityLabel("Planned") }
              }
              .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("day-routine-\(JS.string(id))")
          }
        } footer: { Text(on.isEmpty ? "A rest day." : on.count > 1 ? "These run as one session." : "") }
        if !on.isEmpty {
          Button("Make it a rest day", role: .destructive) { store.apply(Plan.setDayOps(wd, [])) }
        }
      }
      .navigationTitle(PlanView.dayNames[wd])
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("day-done") } }
    }
    .presentationDetents([.medium, .large])
  }
}

/// A routine: its name and exercises, each with its working sets beside it (− and +) and, a tap away, its reps, weight
/// and warm-ups. Edits are a draft until Save; Cancel drops them.
struct RoutineEditor: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  let id: String
  @State private var draft: RoutineDraft?
  @State private var editing: Int?
  @State private var adding = false
  @State private var confirmLeave = false
  @Environment(\.dynamicTypeSize) private var dynamicType

  var body: some View {
    let saved = store.routines.first { JS.string($0["id"]) == id }?.object
    let d = draft?.draft ?? saved ?? [:]
    let dirty = draft != nil && draft?.draft != saved
    List {
      Section("Name") {
        TextField("Name", text: Binding(get: { JS.string(d["name"]) }, set: { v in edit { $0["name"] = .string(v) } }))
          .frame(minHeight: 44).accessibilityIdentifier("routine-name")
      }
      Section {
        ForEach(Array(JS.arrayOf(d["ex"]).enumerated()), id: \.offset) { i, cfg in
          let pyramid = Pyramid.isPyramid(cfg)
          let name = Button { editing = i } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(Today.exerciseName(cfg["id"])).foregroundStyle(.primary)
              // The set count shows once: in the − n + beside it (a pyramid, which has none, keeps it here).
              Text(Self.line(cfg, unit: store.doc.unit, sets: pyramid)).font(.subheadline).foregroundStyle(.secondary)
              if History.storedBeyondRows(cfg) {
                Text("Saved with more sets than a workout holds: it starts with \(RoutineDraft.workingSets(cfg)).")
                  .font(.footnote).foregroundStyle(.secondary).accessibilityIdentifier("routine-sets-note-\(i)")
              }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityIdentifier("routine-ex-\(i)")
          // A pyramid's sets are its own list of targets: those stay in its settings.
          let count = SetCount(n: RoutineDraft.workingSets(cfg), name: Today.exerciseName(cfg["id"]), id: "routine-sets-\(i)") { n in
            edit { RoutineDraft.setSets(&$0, i, n) }
          }
          // At the largest text sizes the name takes the whole width and the count goes under it.
          if dynamicType.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) { name; if !pyramid { count } }
          } else {
            HStack(spacing: 8) { name; if !pyramid { count } }
          }
        }
        .onMove { from, to in edit { var ex = JS.arrayOf($0["ex"]); ex.move(fromOffsets: from, toOffset: to); $0["ex"] = .array(History.cleanupSg(ex)) } }
        .onDelete { set in edit { var ex = JS.arrayOf($0["ex"]); ex.remove(atOffsets: set); $0["ex"] = .array(History.cleanupSg(ex)) } }
        Button("Add exercise") { adding = true }
          .accessibilityIdentifier("add-exercise")
      } header: { Text("Exercises") } footer: { Text("− and + set the working sets for this routine only. Tap an exercise for its reps, weight and warm-ups; swipe to remove; Edit to reorder.") }
    }
    .navigationTitle(JS.string(d["name"]).isEmpty ? "Routine" : JS.string(d["name"]))
    .navigationBarTitleDisplayMode(.inline)
    .navigationBarBackButtonHidden(dirty)
    .toolbar {
      if dirty {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { confirmLeave = true } }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { if let draft { store.apply([draft.saveOp]) }; draft = nil }
            .fontWeight(.semibold).accessibilityIdentifier("routine-save")
        }
      } else {
        ToolbarItem(placement: .topBarTrailing) { EditButton().frame(minWidth: 44, minHeight: 44) }
      }
    }
    .confirmationDialog("Discard your changes?", isPresented: $confirmLeave, titleVisibility: .visible) {
      Button("Discard changes", role: .destructive) { draft = nil; dismiss() }
    }
    .sheet(item: Binding(get: { editing.map(DayItem.init) }, set: { editing = $0?.wd })) { item in
      let ex = JS.arrayOf(d["ex"])
      if item.wd < ex.count {
        ExerciseConfigSheet(cfg: JS.objectOf(ex[item.wd])) { next in
          edit { var xs = JS.arrayOf($0["ex"]); if item.wd < xs.count { xs[item.wd] = .object(next) }; $0["ex"] = .array(xs) }
        }
      }
    }
    .sheet(isPresented: $adding) {
      NavigationStack {
        ExercisesView(pick: { exId in
          let cfg = History.defaultConfig(exId, nil, store.S)
          var c = cfg; c["id"] = exId
          edit { $0["ex"] = .array(JS.arrayOf($0["ex"]) + [.object(c)]) }
          adding = false
        })
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { adding = false } } }
      }
    }
    .accessibilityIdentifier("routine-editor")
  }

  private func edit(_ change: (inout Obj) -> Void) {
    // The routine as it is when editing begins is the base: Save sends only what changed from it.
    var d = draft ?? RoutineDraft(base: store.routines.first { JS.string($0["id"]) == id }?.object, id: id)
    change(&d.draft)
    draft = d
  }

  /// "8 reps · 60 kg" (with `sets`: "3 × 8 · 60 kg"): the targets a workout starts from, as set by hand.
  static func line(_ cfg: JSON, unit: String, sets: Bool = true) -> String {
    let mode = History.modeOf(cfg)
    let n = "\(RoutineDraft.workingSets(cfg))"   // the rows a workout starts with, never the raw number
    var parts: [String]
    switch mode {
    case "cardio": parts = ["\(sets ? "\(n) × " : "")\(Labels.num(JS.truthy(cfg["min"]) ? cfg["min"] : .number(20))) min"]
    case "time": parts = ["\(sets ? "\(n) × " : "")\(History.fmtSec(JS.truthy(cfg["sec"]) ? cfg["sec"] : .number(45)))"]
    default:
      // A rep range from an old progression policy is not shown: the workout starts at `reps`, nothing moves it.
      parts = [sets ? "\(n) × \(Labels.num(cfg["reps"]))" : "\(Labels.num(cfg["reps"])) reps"]
    }
    if JS.gt(cfg["weight"], 0) { parts.append("\(History.isBw(cfg) ? "+" : "")\(Labels.num(cfg["weight"])) \(unit)") }
    if History.isPerSide(cfg) { parts.append("per side") }
    return parts.joined(separator: " · ")
  }
}

/// One exercise of a routine: how it is logged and the targets it starts from. Targets are manual (audit 021): an old
/// progression policy (`prog`, a rep range, a most-sets) stays in the document for the web and backups, unread here.
struct ExerciseConfigSheet: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State var cfg: Obj
  let save: (Obj) -> Void

  var body: some View {
    let C: JSON = .object(cfg)
    let mode = History.modeOf(C)
    let unit = store.doc.unit
    NavigationStack {
      Form {
        Section {
          Picker("Logged as", selection: binding("mode", default: mode)) {
            Text("Weight × reps").tag("reps"); Text("Time").tag("time"); Text("Cardio").tag("cardio")
          }
        }
        Section("Sets") {
          row("Sets", "sets", step: 1, min: 1)
          switch mode {
          case "cardio":
            row("Minutes", "min", step: 1, min: 1)
            row("Speed (km/h)", "speed", step: 0.5, min: 0)
          case "time":
            row("Seconds", "sec", step: 5, min: 5)
            row("Added weight (\(unit))", "weight", step: Progression.weightIncrement(C, .string(unit)), min: 0)
          default:
            row("Reps", "reps", step: History.repStep(C), min: 1)
            row(History.isBw(C) ? "Added weight (\(unit))" : "Weight (\(unit))", "weight", step: Progression.weightIncrement(C, .string(unit)), min: 0)
            row("Warm-up sets", "warmupSets", step: 1, min: 0)
          }
        }
        if mode != "cardio" {
          Section {
            if mode == "reps" { row("Weight step (\(unit))", "inc", step: 0.5, min: 0) }
          } footer: { Text(mode == "reps" ? "What − and + change the weight by. 0 uses the exercise's default. Nothing changes your targets for you." : "Nothing changes your targets for you.") }
          Section {
            Toggle("Per side", isOn: Binding(get: { History.isPerSide(C) }, set: { v in cfg["side"] = v ? .bool(true) : nil }))
            if mode == "reps" {
              Toggle("Bodyweight", isOn: Binding(get: { History.isBw(C) }, set: { v in cfg["bodyweight"] = .bool(v) }))
              Toggle("Last set to failure", isOn: Binding(get: { cfg["lastToFailure"] == .bool(true) }, set: { v in cfg["lastToFailure"] = v ? .bool(true) : nil }))
            }
            row("Rest (seconds, 0: default)", "restSec", step: 15, min: 0)
          }
        }
      }
      .navigationTitle(Today.exerciseName(cfg["id"]))
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        ToolbarItem(placement: .confirmationAction) { Button("Done") { save(cfg); dismiss() }.accessibilityIdentifier("config-done") }
      }
    }
  }

  private func binding(_ key: String, default d: String) -> Binding<String> {
    Binding(get: { cfg[key]?.string ?? d }, set: { cfg[key] = .string($0) })
  }

  /// A labelled number with 44-point − and + (NumberField); 0 for an optional field removes it.
  private func row(_ label: String, _ key: String, step: Double, min: Double) -> some View {
    HStack {
      Text(label)
      Spacer()
      NumberField(value: JS.isNullish(cfg[key]) ? (min > 0 ? min : 0) : JS.number(cfg[key]), unit: label, step: step, id: "cfg-\(key)", live: true) { v in
        let x = Swift.max(min, v ?? min)
        cfg[key] = (x == 0 && min == 0 && key != "weight") ? nil : .num(x)
      }
      .frame(width: 150)
    }
  }
}

/// "3 sets" between − and +, 44 points each: the working sets of one exercise in one routine.
private struct SetCount: View {
  let n: Int
  let name: String
  let id: String
  let change: (Int) -> Void

  var body: some View {
    HStack(spacing: 0) {
      Button { change(n - 1) } label: { Image(systemName: "minus").frame(width: 44, height: 44).contentShape(Rectangle()) }
        .disabled(n <= 1)
        .accessibilityLabel("Fewer sets, \(name)").accessibilityValue(n == 1 ? "1 set" : "\(n) sets").accessibilityIdentifier("\(id)-minus")
      Text(n == 1 ? "1 set" : "\(n) sets")
        .font(.subheadline.monospacedDigit()).lineLimit(1).fixedSize()
        .accessibilityHidden(true)   // read from the group below: alone, in a swipeable row, the audit took it for a tiny target
      Button { change(n + 1) } label: { Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle()) }
        .disabled(n >= RoutineDraft.maxSets)
        .accessibilityLabel("More sets, \(name)").accessibilityValue(n == 1 ? "1 set" : "\(n) sets").accessibilityIdentifier("\(id)-plus")
    }
    .buttonStyle(.borderless)
    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
    .accessibilityElement(children: .contain)
    .accessibilityLabel(n == 1 ? "1 set" : "\(n) sets")
    .accessibilityIdentifier(id)
  }
}
