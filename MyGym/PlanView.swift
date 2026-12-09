import SwiftUI

/// The Plan tab: what each weekday holds, and the routines.
struct PlanView: View {
  @Environment(GymStore.self) private var store
  @State private var day: Int?
  @State private var newRoutine: String?
  @State private var deleting: JSON?
  /// A routine just created opens in the editor, wherever the list put it.
  @State private var opened: String?

  static let dayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

  var body: some View {
    List {
      Section("Week") {
        ForEach(Plan.order(store.S), id: \.self) { wd in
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
      Section {
        ForEach(Array(store.routines.enumerated()), id: \.offset) { _, r in
          NavigationLink { RoutineEditor(id: JS.string(r["id"])) } label: {
            VStack(alignment: .leading, spacing: 2) {
              Text(JS.string(r["name"]))
              Text("\(JS.arrayOf(r["ex"]).count) exercises").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
          }
          .accessibilityIdentifier("routine-\(JS.string(r["id"]))")
          .swipeActions { Button("Delete", role: .destructive) { deleting = r["id"] } }
        }
      } header: { Text("Routines") }
      Section {
        NavigationLink { ExercisesView() } label: { Text("Exercises").frame(minHeight: 44) }
          .accessibilityIdentifier("open-exercises")
      }
    }
    .listStyle(.plain)
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button { newRoutine = "" } label: { Image(systemName: "plus").frame(minWidth: 44, minHeight: 44) }
          .accessibilityLabel("New routine").accessibilityIdentifier("new-routine")
      }
    }
    .accessibilityIdentifier("screen.plan")
    .navigationTitle("Plan")
    .sheet(item: Binding(get: { day.map(DayItem.init) }, set: { day = $0?.wd })) { item in DaySheet(wd: item.wd) }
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
    } message: { Text("Its days in the week go back to rest. Workouts you logged with it stay.") }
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
          Button("Make it a rest day", role: .destructive) { store.apply(Plan.setDayOps(wd, [])) }.frame(minHeight: 44)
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
/// and progression. Edits are a draft until Save; Cancel drops them.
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
          let row = HStack(spacing: 8) {
            Button { editing = i } label: {
              VStack(alignment: .leading, spacing: 2) {
                Text(Today.exerciseName(cfg["id"])).foregroundStyle(.primary)
                Text(Self.line(cfg, unit: store.doc.unit)).font(.subheadline).foregroundStyle(.secondary)
              }
              .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("routine-ex-\(i)")
            // A pyramid's sets are its own list of targets: those stay in its settings.
            if !Pyramid.isPyramid(cfg) {
              SetCount(n: RoutineDraft.workingSets(cfg), name: Today.exerciseName(cfg["id"]), id: "routine-sets-\(i)") { n in
                edit { RoutineDraft.setSets(&$0, i, n) }
              }
            }
          }
          // At the largest text sizes the count goes under the name, so neither is squeezed to a sliver.
          if dynamicType.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) { row }
          } else { row }
        }
        .onMove { from, to in edit { var ex = JS.arrayOf($0["ex"]); ex.move(fromOffsets: from, toOffset: to); $0["ex"] = .array(History.cleanupSg(ex)) } }
        .onDelete { set in edit { var ex = JS.arrayOf($0["ex"]); ex.remove(atOffsets: set); $0["ex"] = .array(History.cleanupSg(ex)) } }
        Button("Add exercise") { adding = true }.frame(minHeight: 44)
          .accessibilityIdentifier("add-exercise")
      } header: { Text("Exercises") } footer: { Text("− and + set the working sets for this routine only. Tap an exercise for its reps, weight and progression; swipe to remove; Edit to reorder.") }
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

  /// "3 × 8 · 60 kg · Linear progression"
  static func line(_ cfg: JSON, unit: String) -> String {
    let mode = History.modeOf(cfg)
    let n = Labels.num(cfg["sets"] ?? .number(1))
    var parts: [String]
    switch mode {
    case "cardio": parts = ["\(n) × \(Labels.num(JS.truthy(cfg["min"]) ? cfg["min"] : .number(20))) min"]
    case "time": parts = ["\(n) × \(History.fmtSec(JS.truthy(cfg["sec"]) ? cfg["sec"] : .number(45)))"]
    default:
      let range = JS.gt(cfg["repsMin"], 0) && JS.number(cfg["repsMin"]) < JS.number(cfg["reps"]) ? "\(Labels.num(cfg["repsMin"]))–" : ""
      parts = ["\(n) × \(range)\(Labels.num(cfg["reps"]))"]
    }
    if JS.gt(cfg["weight"], 0) { parts.append("\(History.isBw(cfg) ? "+" : "")\(Labels.num(cfg["weight"])) \(unit)") }
    if History.isPerSide(cfg) { parts.append("per side") }
    let policy = Progression.policyFor(cfg, nil, mode)
    if policy != "off" { parts.append(ExerciseConfigSheet.policyNames[policy] ?? policy) }
    return parts.joined(separator: " · ")
  }
}

/// One exercise of a routine: how it is logged and how it progresses (the web's exercise settings).
struct ExerciseConfigSheet: View {
  @Environment(GymStore.self) private var store
  @Environment(\.dismiss) private var dismiss
  @State var cfg: Obj
  let save: (Obj) -> Void

  static let policyNames = ["off": "No automatic progression", "linear": "Linear progression", "greyskull": "Greyskull LP",
                            "double": "Double progression", "triple": "Triple progression", "time": "Add time"]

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
          .frame(minHeight: 44)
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
            row(Progression.policyFor(C, nil, mode) == "double" || Progression.policyFor(C, nil, mode) == "triple" ? "Reps, top of range" : "Reps", "reps", step: History.repStep(C), min: 1)
            if ["double", "triple"].contains(Progression.policyFor(C, nil, mode)) { row("Reps, bottom of range", "repsMin", step: History.repStep(C), min: 1) }
            if Progression.policyFor(C, nil, mode) == "triple" { row("Most sets", "setsMax", step: 1, min: 1) }
            row(History.isBw(C) ? "Added weight (\(unit))" : "Weight (\(unit))", "weight", step: Progression.weightIncrement(C, .string(unit)), min: 0)
            row("Warm-up sets", "warmupSets", step: 1, min: 0)
          }
        }
        if mode != "cardio" {
          Section {
            Picker("Progression", selection: Binding(get: { Progression.policyFor(C, nil, mode) }, set: { v in cfg["prog"] = .string(v) })) {
              ForEach(Progression.policiesFor[mode] ?? ["off"], id: \.self) { Text(Self.policyNames[$0] ?? $0).tag($0) }
            }
            .frame(minHeight: 44)
            if mode == "reps" { row("Weight step (\(unit))", "inc", step: 0.5, min: 0) }
          } footer: { Text(mode == "reps" ? "A weight step of 0 uses the exercise's default." : "") }
          Section {
            Toggle("Per side", isOn: Binding(get: { History.isPerSide(C) }, set: { v in cfg["side"] = v ? .bool(true) : nil })).frame(minHeight: 44)
            if mode == "reps" {
              Toggle("Bodyweight", isOn: Binding(get: { History.isBw(C) }, set: { v in cfg["bodyweight"] = .bool(v) })).frame(minHeight: 44)
              Toggle("Last set to failure", isOn: Binding(get: { cfg["lastToFailure"] == .bool(true) }, set: { v in cfg["lastToFailure"] = v ? .bool(true) : nil })).frame(minHeight: 44)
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
