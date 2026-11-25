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
    // Swiped down or Done: either way back to Home (swiping used to leave an empty Workout tab behind).
    .sheet(item: Binding(get: { store.summary.map(SummaryItem.init) }, set: { if $0 == nil { store.summary = nil; tab = .home } })) { item in
      SummaryView(finished: item.finished, unit: store.doc.unit) { store.summary = nil; tab = .home }
    }
  }

  private func session(_ a: Obj) -> some View {
    let entries = JS.arrayOf(a["entries"])
    let units = History.supersetUnits(entries)
    return ScrollView {
      LazyVStack(spacing: 12) {
        SessionHeader(active: a)
        ForEach(Array(units.enumerated()), id: \.offset) { _, unit in
          VStack(spacing: 8) {
            if unit.count > 1 {
              Text(Session.supersetMeta(entries, unit, onTarget: true).name.isEmpty ? "Superset" : Session.supersetMeta(entries, unit, onTarget: true).name)
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(unit, id: \.self) { idx in EntryCard(idx: idx, entry: entries[idx]) }
          }
        }
      }
      .padding(.horizontal, 12).padding(.vertical)   // 12, not 16: room for 44-point steppers in a set row
    }
    .accessibilityIdentifier("screen.workout")
    .scrollDismissesKeyboard(.interactively)
    .background(Color(.systemGroupedBackground))
    // Saving sits at the bottom, under the thumb, with how far the session got; the rest timer rides above it.
    .safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: 8) {
        if let r = store.rest { RestBar(rest: r) }
        Button { confirmFinish = true } label: {
          HStack {
            Text("Save workout").fontWeight(.semibold)
            Spacer()
            Text(Today.setsLabel(.object(a))).monospacedDigit()
          }
          .padding(.horizontal, 18).padding(.vertical, 15)
          .foregroundStyle(Theme.onAccent)
          .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("finish")
      }
      .padding(.horizontal).padding(.vertical, 8)
      .background(.bar)
    }
    // In the middle of the screen: what happens to the sets still open is the question.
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
      Button("Discard workout", role: .destructive) { store.discard(); tab = .home }
      Button("Cancel", role: .cancel) {}
    } message: { Text("Nothing of it is saved.") }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Toggle(isOn: Binding(get: { store.autoRest }, set: { store.autoRest = $0 })) {
            Label("Rest timer after each set", systemImage: "timer")
          }
          .accessibilityIdentifier("rest-toggle")
          Divider()
          Button(role: .destructive) { confirmDiscard = true } label: { Label("Discard workout", systemImage: "trash") }
            .accessibilityIdentifier("discard")
        } label: { Image(systemName: "ellipsis").accessibilityLabel("More") }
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
}

/// Above the exercises: how long the session has run (it counts by itself) and how far it got.
private struct SessionHeader: View {
  let active: Obj

  var body: some View {
    let done = History.setsDone(.object(active)), total = History.setUnitsTotal(active["entries"])
    let start = Date(timeIntervalSince1970: JS.number(active["start"]) / 1000)
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .firstTextBaseline) {
        Label { Text(timerInterval: start...Date.distantFuture, countsDown: false).monospacedDigit() } icon: { Image(systemName: "stopwatch") }
          .font(.headline)
        Spacer()
        Text(total > 0 ? "\(Int((done / total * 100).rounded()))%" : "").font(.headline.monospacedDigit()).foregroundStyle(Theme.accent)
          .contentTransition(.numericText(value: done))
      }
      ProgressView(value: total > 0 ? done / total : 0).tint(Theme.accent)
        .animation(.spring(duration: 0.4), value: done)
    }
    .padding(.horizontal, 4).padding(.bottom, 4)
    .accessibilityElement(children: .combine)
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
    let finished = Today.entryDone(entry)
    VStack(alignment: .leading, spacing: 6) {
      HStack(alignment: .firstTextBaseline) {
        Text(Today.exerciseName(entry["id"])).font(.title3.weight(.semibold))
        Spacer()
        if finished {
          Image(systemName: "checkmark.seal.fill").font(.title3).foregroundStyle(Theme.accent)
            .transition(.scale.combined(with: .opacity)).accessibilityLabel("Exercise done")
        }
      }
      if let why = entry["plan"]["why"]?.array?.first?.string {
        Text(Self.fill(why, entry["plan"]["why"]?.array ?? [])).font(.subheadline).foregroundStyle(Theme.accent)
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
      .font(.subheadline).buttonStyle(.borderless)
      .labelStyle(TapTarget())
    }
    .padding(12)
    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Theme.accent, lineWidth: finished ? 2 : 0) }
    .animation(.spring(duration: 0.35), value: finished)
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
    HStack(spacing: 6) {
      Text(number).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 22, alignment: .leading)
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
        .contentTransition(.symbolEffect(.replace))
        .symbolEffect(.bounce, value: done)
        .frame(width: 44, height: 44).contentShape(Rectangle())
    }
    .buttonStyle(.borderless)
    .accessibilityLabel(done ? "Done" : "Not done")
    .accessibilityIdentifier(id)
  }
}

/// A number typed or stepped: − and + move by `step`, the field takes what you type and saves it when you leave it.
struct NumberField: View {
  let value: Double
  let unit: String
  let step: Double
  let id: String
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
        .keyboardType(.decimalPad).multilineTextAlignment(.center).font(.body.monospacedDigit())
        .frame(minWidth: 40).focused($focused)
        .accessibilityIdentifier(id)
        .onChange(of: focused) { _, now in if !now { save() } }
        .onChange(of: text) { _, t in if live, focused, let v = Self.parse(t), v != value { commit(v) } }
        .onSubmit(save)
      Button { commit(Progression.addStep(.num(value.isNaN ? 0 : value), step, step)) } label: { Image(systemName: "plus").frame(width: 44, height: 44).contentShape(Rectangle()) }
        .accessibilityLabel("More \(unit)").accessibilityIdentifier("\(id)-plus")
    }
    .buttonStyle(.borderless)
    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10))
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
        Button { store.addRest(30) } label: { Text("+30 s").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
          .accessibilityIdentifier("rest-plus")
        Button { store.skipRest() } label: { Text(left > 0 ? "Skip" : "OK").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
          .accessibilityIdentifier("rest-skip")
      }
      .padding(.horizontal, 16).padding(.vertical, 2)
      .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
  }
}

/// After finishing: the volume, big, how long and how many sets, and the records it set.
private struct SummaryView: View {
  let finished: Live.Finished
  let unit: String
  let done: () -> Void
  @State private var shown = false
  @State private var counted = 0.0
  @State private var confetti = true
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let w = JSON.object(finished.workout)
    let vol = JS.number(w["vol"])
    ScrollView {
      VStack(spacing: 14) {
        Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundStyle(Theme.accent)
          .scaleEffect(shown ? 1 : 0.3).opacity(shown ? 1 : 0).padding(.top, 28).accessibilityHidden(true)
        Text("Workout saved").font(.headline).foregroundStyle(.secondary)
        // Counts up from zero as the sheet opens: every number on the way, at the final number's width from the
        // start. (A numericText transition from "0" to "7960" with a bouncy spring drew the digits over each other.)
        CountingNumber(value: counted, final: vol, unit: unit)
          .font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit()
          .foregroundStyle(Theme.accent).accessibilityLabel("\(Today.num(vol)) \(unit)").accessibilityIdentifier("summary-volume")
        Text("volume · \(Today.sessionLine(w))").font(.subheadline).foregroundStyle(.secondary)
          .accessibilityIdentifier("summary-line")
        if !finished.prs.isEmpty || !finished.e1prs.isEmpty {
          Card {
            Label("\(finished.prs.count + finished.e1prs.count) new \(finished.prs.count + finished.e1prs.count == 1 ? "record" : "records")", systemImage: "trophy.fill")
              .font(.headline).foregroundStyle(Theme.accent)
              .symbolEffect(.bounce, options: .repeat(2), value: shown)
            ForEach(Array(finished.prs.enumerated()), id: \.offset) { _, id in Text(Today.exerciseName(id)) }
            ForEach(Array(finished.e1prs.enumerated()), id: \.offset) { _, r in
              Text("\(Today.exerciseName(r["id"])) · est. 1RM \(Today.num(JS.number(r["est"]))) \(unit)")
            }
          }
          .padding(.top, 10)
        }
      }
      .padding()
    }
    // Behind the text, not over it, and gone once it has fallen (its timeline stops with it).
    .background {
      ZStack {
        Color(.systemGroupedBackground)
        if confetti && !reduceMotion { Confetti().allowsHitTesting(false).accessibilityHidden(true) }
      }
      .ignoresSafeArea()
    }
    .onAppear {
      UINotificationFeedbackGenerator().notificationOccurred(.success)
      if reduceMotion { shown = true; counted = vol; confetti = false; return }
      // One animation per thing that moves: the tick pops in, the number counts up evenly.
      withAnimation(.spring(duration: 0.5, bounce: 0.3)) { shown = true }
      withAnimation(.easeOut(duration: 1.2).delay(0.15)) { counted = vol }
    }
    .task { try? await Task.sleep(for: .seconds(Confetti.duration + 0.2)); confetti = false }
    .safeAreaInset(edge: .bottom) {
      Button(action: done) {
        Text("Done").fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 15)
          .foregroundStyle(Theme.onAccent)
          .background(Theme.accent, in: RoundedRectangle(cornerRadius: 16))
      }
      .buttonStyle(.plain)
      .accessibilityIdentifier("summary-done")
      .padding(.horizontal).padding(.bottom, 8)
    }
    .accessibilityElement(children: .contain)  // a container: its own id must not replace the buttons' ids
    .accessibilityIdentifier("summary")
  }
}

/// A number as it counts: SwiftUI interpolates `value` frame by frame (Animatable), and the hidden final number
/// keeps the width, so the line does not re-centre as digits are added.
private struct CountingNumber: View, Animatable {
  var value: Double
  let final: Double
  let unit: String
  var animatableData: Double { get { value } set { value = newValue } }
  var body: some View {
    ZStack {
      Text("\(Today.num(final)) \(unit)").hidden()
      Text("\(Today.num(value == final ? value : value.rounded())) \(unit)")
    }
  }
}

/// A short burst of confetti in the accent's colours, falling once behind the summary.
private struct Confetti: View {
  static let duration = 3.0
  private struct Bit { let x, speed, drift, spin, size: Double; let color: Color }
  // @State: drawn once. A plain `let` was drawn again each time the summary re-rendered, and every bit jumped.
  @State private var bits: [Bit] = (0..<70).map { _ in
    Bit(x: .random(in: 0...1), speed: .random(in: 0.6...1.2), drift: .random(in: -0.15...0.15), spin: .random(in: 2...8),
        size: .random(in: 5...10), color: [Theme.accent, .yellow, .white, .orange].randomElement()!)
  }
  @State private var start = Date()

  var body: some View {
    TimelineView(.animation) { ctx in
      let t = ctx.date.timeIntervalSince(start)
      Canvas { g, size in
        guard t < Self.duration else { return }
        for b in bits {
          let y = (t * b.speed - 0.15) * size.height
          let x = (b.x + b.drift * t) * size.width
          g.opacity = max(0, 1 - t / Self.duration)
          var r = g
          r.translateBy(x: x, y: y)
          r.rotate(by: .radians(t * b.spin))
          r.fill(Path(CGRect(x: -b.size / 2, y: -b.size / 4, width: b.size, height: b.size / 2)), with: .color(b.color))
        }
      }
    }
  }
}

/// A label whose whole row is the button and at least 44 points tall (Apple's minimum tap target).
struct TapTarget: LabelStyle {
  func makeBody(configuration: Configuration) -> some View {
    HStack(spacing: 6) { configuration.icon; configuration.title }
      .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
  }
}
