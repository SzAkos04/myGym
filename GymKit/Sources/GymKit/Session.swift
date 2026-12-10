import Foundation

/// Ports of frontend/src/lib/session-start.js, session-merge.js, supersetFlow.js, superset-meta.js (supersetMeta),
/// finish-workout.js and onerm.js: starting a session from the plan, moving through it, finishing it.
public enum Session {
  // MARK: starting (session-start.js, session-merge.js)

  public static func startsFromLast(_ st: JSON?) -> Bool { st["startFrom"] == .string("last") }

  /// One planned exercise built for today: `{ target, plan, sets, planned }`. Targets are manual (audit 021): the
  /// rows are the routine's own numbers, or with "start from last time" each working set's Previous (the same set
  /// last time, its done sides only), the plan wherever there is none. Nothing adds weight or reps: a stored
  /// progression policy (`prog`, `excludeFromProgression`, a routine's policy) is kept in the document and not read.
  /// Warm-ups, back-off steps, drops and failure plans are built on top, as before.
  public static func buildPlannedEntry(_ stored: JSON?, _ cfg: JSON?, _ routine: JSON?, noProg: Bool = false) -> Obj {
    let meaning = Dumbbells.dbLoadFor(stored, cfg)
    let st = Dumbbells.historyAs(stored, cfg["id"], meaning)
    let plan: Obj = ["policy": .string("off"), "kind": .string("off")]
    let mode = History.modeOf(cfg)
    let step = mode == "reps" ? Progression.weightIncrement(cfg, st["unit"]) : Exercises.defaultIncrement(cfg["id"], st["unit"])
    let owned = mode == "reps" ? Dumbbells.ownedWeightsFor(st, cfg) : nil
    let ramp: JSON = owned.map { .array($0.map(JSON.num)) } ?? .num(step)
    let backoffStep = mode == "reps" && JS.truthy(Backoff.backoffStepOf(cfg, st["unit"])) ? step : 0
    // The routine's rows (its weight, else last time's weight unchanged; its reps and seconds), work sets only.
    var noWarm = JS.objectOf(cfg); noWarm["warmupSets"] = nil
    var opts: Obj = ["step": ramp, "useTarget": .bool(true), "planReps": .bool(true)]
    opts["rid"] = routine["id"]
    var work = History.buildSets(st, .object(noWarm), opts)
    if startsFromLast(st) { work = fromLast(st, cfg, work) }
    var rows = work
    let floor = JSON.num(History.barFloor(st, cfg["id"]))
    for _ in 0..<History.warmupCount(cfg) { rows = History.insertWarmupRow(rows, mode, cfg, step: ramp, floor: floor) }
    if backoffStep != 0 { rows = Backoff.applyBackoff(rows, .num(backoffStep)) }
    let sets: [JSON]
    switch Plates.dropGrid(st, cfg) {
    case .fn(let f): sets = History.applyIntensifierPlan(rows, cfg, gridFn: f)
    case .step(let s): sets = History.applyIntensifierPlan(rows, cfg, grid: .num(s))
    }
    var target = JS.objectOf(cfg)
    if meaning != "as" { target["dbLoad"] = .string(meaning) }
    target["rowReps"] = nil
    target["backoffStep"] = backoffStep != 0 ? .num(backoffStep) : nil
    return ["target": .object(target), "plan": .object(plan), "sets": .array(sets), "planned": .object(Progression.plannedOf(cfg))]
  }

  /// "Start from last time", literally: each working row takes its Previous's numbers (History.previousRows, the
  /// k-th working set of the newest earlier session logged the same way). A per-side set takes each side that was
  /// done and keeps the plan for a side left open; a set not done then, or no earlier session, keeps the plan.
  static func fromLast(_ st: JSON?, _ cfg: JSON?, _ work: [JSON]) -> [JSON] {
    var probe = JS.objectOf(cfg); probe["sets"] = .array(work); probe["target"] = cfg ?? .null
    let prev = History.previousRows(st, .object(probe), active: nil)
    return work.indices.map { i in
      guard i < prev.count, let p = prev[i]?.row else { return work[i] }
      var row = JS.objectOf(work[i])
      if WorkoutModel.isSideSet(work[i]) {
        let from = WorkoutModel.isSideSet(p) ? p : .object(WorkoutModel.makeSideSet(p))
        let both = WorkoutModel.isSideSet(p) ? nil : from
        var sides = JS.objectOf(row["sides"])
        for k in ["L", "R"] {
          let s = from["sides"][k]
          guard both != nil || s["done"] == .bool(true) else { continue }
          var side = JS.objectOf(sides[k])
          for f in ["w", "r"] where !JS.isNullish(s[f]) { side[f] = s[f] }
          sides[k] = .object(side)
        }
        row["sides"] = .object(sides)
        return .object(WorkoutModel.syncSideAggregate(.object(row)))
      }
      // The fields this kind of row has (a timed row has no reps, a cardio row no weight), plus an incline.
      for f in ["w", "r", "sec", "min", "speed", "incline"] where !JS.isNullish(p[f]) && (row.keys.contains(f) || f == "incline") {
        row[f] = p[f]
      }
      return .object(row)
    }
  }

  /// The plan an entry was built from (what "Edit exercise" opens on): its target with the plan's own numbers.
  public static func plannedConfigOf(_ entry: JSON?) -> Obj {
    var out = JS.objectOf(entry["target"])
    guard let planned = entry["planned"], JS.truthy(planned) else { return out }
    for key in ["sets", "reps", "repsMin", "sec"] {
      if !JS.isNullish(planned[key]) { out[key] = planned[key] } else if key == "repsMin" { out["repsMin"] = nil }
    }
    return out
  }

  public static func buildSessionEntries(_ st: JSON?, _ r: JSON?) -> [JSON] {
    let noProg = r["excludeFromProgression"] == .bool(true)
    return (JS.truthy(r) ? JS.arrayOf(r["ex"]) : []).map { cfg in
      var o: Obj = ["id": cfg["id"] ?? .null]
      if cfg["id"] == nil { o["id"] = nil }
      o["sg"] = cfg["sg"]
      for (k, v) in buildPlannedEntry(st, cfg, r, noProg: noProg) { o[k] = v }
      if noProg { o["noProg"] = .bool(true) }
      return .object(o)
    }
  }

  /// Today's routines as one session: each entry stamped with the routine it came from.
  public static func buildCombinedEntries(_ st: JSON?, _ routineIds: JSON?) -> (entries: [JSON], routineIds: [JSON], routines: [JSON]) {
    let ids: [JSON] = JS.isNullish(routineIds) ? [] : (routineIds!.array ?? [routineIds!])
    var seen = Set<JSON>()
    let routines: [JSON] = ids.filter { JS.truthy($0) && seen.insert($0).inserted }
      .compactMap { id in JS.arrayOf(st["routines"]).first { $0["id"] == id } }
    let entries = routines.flatMap { r in buildSessionEntries(st, r).map { e -> JSON in var o = JS.objectOf(e); o["rid"] = r["id"]; return .object(o) } }
    return (entries, routines.map { $0["id"] ?? .null }, routines)
  }

  public static func deriveSessionName(_ names: [String]) -> String? {
    if names.isEmpty { return nil }
    if names.count <= 3 { return names.joined(separator: " + ") }
    return "\(names[0]) + \(names[1]) + \(names.count - 2) more"
  }

  // MARK: moving through it (supersetFlow.js, superset-meta.js)

  static func hasWork(_ entries: [JSON], _ idx: Int) -> Bool {
    idx >= 0 && idx < entries.count && JS.arrayOf(entries[idx]["sets"]).contains { !JS.truthy($0["done"]) }
  }

  public static func nextUnfinishedUnit(_ entries: [JSON], _ units: [[Int]], _ fromIdx: Int) -> [Int]? {
    guard !units.isEmpty else { return nil }
    let current = units.firstIndex { $0.contains(fromIdx) }
    let ordered = current.map { Array(units[($0 + 1)...]) + Array(units[..<$0]) } ?? units
    return ordered.first { $0.contains { hasWork(entries, $0) } }
  }

  public static func insertionIndexAfterCurrentUnit(_ units: [[Int]], _ currentIndex: Int, _ entryCount: Int) -> Int {
    let length = Swift.max(0, entryCount)
    guard let unit = units.first(where: { $0.contains(currentIndex) }), let m = unit.max() else { return length }
    return Swift.min(length, m + 1)
  }

  public static func restAfterSet(unitDone: Bool, lastUnit: Bool) -> Bool { !unitDone || !lastUnit }
  public static func restOnRecheck(timerRunning: Bool, unitDone: Bool, lastUnit: Bool) -> Bool { !timerRunning && restAfterSet(unitDone: unitDone, lastUnit: lastUnit) }

  public static let sgNameMax = 40
  /// `{ name, rest }` of a superset group (the members' targets for session entries).
  public static func supersetMeta(_ list: [JSON], _ unit: [Int], onTarget: Bool = false) -> (name: String, rest: Double) {
    var name = "", rest = 0.0
    for idx in unit {
      let item: JSON? = idx >= 0 && idx < list.count ? list[idx] : nil
      let f: JSON? = onTarget ? (JS.truthy(item["target"]) ? item["target"] : .object([:])) : (JS.truthy(item) ? item : .object([:]))
      if name.isEmpty, let s = f["sgName"]?.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
        name = History.utf16Prefix(s.trimmingCharacters(in: .whitespacesAndNewlines), sgNameMax)
      }
      if rest == 0, JS.number(f["sgRest"]) > 0 { rest = JS.round(JS.number(f["sgRest"])) }
    }
    return (name, rest)
  }

  /// The rest after a set: a superset's own, else the longest of its members' (or the profile's default).
  public static func restSecFor(_ entries: [JSON], _ unit: [Int], _ defaultRestSec: Double, setRest: (idx: Int, sec: Double)? = nil) -> Double {
    let fallback = defaultRestSec > 0 ? defaultRestSec : 0
    if unit.isEmpty { return fallback }
    if unit.count > 1 { let (_, rest) = supersetMeta(entries, unit, onTarget: true); if rest > 0 { return rest } }
    return unit.reduce(0) { longest, idx in
      let own: Double = setRest.map { $0.idx == idx && $0.sec > 0 ? $0.sec : .nan } ?? .nan
      let o = own.isNaN ? JS.number(idx < entries.count ? entries[idx]["target"]["restSec"] : nil) : own
      return JS.max(longest, o > 0 ? o : fallback)
    }
  }

  public static func warmupRestSecFor(_ entry: JSON?, _ setIdx: Int, _ workRestSec: Double) -> Double {
    let sets = JS.arrayOf(entry["sets"])
    guard setIdx >= 0, setIdx < sets.count, WorkoutModel.isWarmupRow(sets[setIdx]) else { return workRestSec }
    guard let next = sets[(setIdx + 1)...].first(where: { !JS.truthy($0["done"]) }), WorkoutModel.isWarmupRow(next) else { return workRestSec }
    let own = JS.number(entry["target"]["warmupRestSec"])
    return own > 0 ? own : workRestSec
  }

  /// Where a superset goes after a set: `{ unitDone, roundDone, nextIdx }`, nil outside one.
  public static func supersetFlowStep(_ entries: [JSON], _ unit: [Int], _ fromIdx: Int) -> (unitDone: Bool, roundDone: Bool, nextIdx: Int?)? {
    guard unit.count > 1, let pos = unit.firstIndex(of: fromIdx) else { return nil }
    if !unit.contains(where: { hasWork(entries, $0) }) { return (true, false, nil) }
    let wrapped = Array(unit[(pos + 1)...]) + Array(unit[...pos])
    let nextIdx = wrapped.first { hasWork(entries, $0) }
    let roundDone = !unit[(pos + 1)...].contains { hasWork(entries, $0) }
    return (false, roundDone, nextIdx)
  }

  // MARK: finishing (finish-workout.js)

  public static let forgottenGapMs = 20.0 * 60 * 1000

  /// `keepTime`: an open hold keeps the time it has ("Finish as logged": the saved workout is the log); otherwise, as
  /// the web does it, the plan a displaced hold set aside goes back.
  static func finishedRow(_ set: JSON, keepTime: Bool = false) -> JSON {
    guard JS.truthy(set) else { return set }
    let sideMarked = WorkoutModel.isSideSet(set) && (!JS.isNullish(set["sides"]["L"]["weightOrigin"]) || !JS.isNullish(set["sides"]["R"]["weightOrigin"]))
    if JS.isNullish(set["planSec"]) && JS.isNullish(set["weightOrigin"]) && !sideMarked { return set }
    var rest = JS.objectOf(set)
    rest["planSec"] = nil; rest["weightOrigin"] = nil
    if sideMarked {
      var sides = JS.objectOf(rest["sides"])
      for k in ["L", "R"] { var s = JS.objectOf(sides[k]); s["weightOrigin"] = nil; sides[k] = .object(s) }
      rest["sides"] = .object(sides)
    }
    if JS.isNullish(set["planSec"]) || JS.truthy(rest["done"]) || keepTime { return .object(rest) }
    rest["sec"] = set["planSec"]
    return .object(rest)
  }

  static func rowLengthMs(_ set: JSON) -> Double {
    let n = { (v: JSON?) -> Double in JS.number(v) > 0 ? JS.number(v) : 0 }
    if WorkoutModel.isSideSet(set) { return (n(set["sides"]["L"]["sec"]) + n(set["sides"]["R"]["sec"])) * 1000 }
    return n(set["min"]) * 60000 + n(set["sec"]) * 1000
  }

  /// When a session ended: the finish tap, unless it was left open after the last unbroken run of sets.
  public static func sessionEnd(_ active: JSON?, now: Double, gap: Double = forgottenGapMs) -> Double {
    let ticks = JS.arrayOf(active["entries"]).flatMap { JS.arrayOf($0["sets"]) }
      .filter { WorkoutModel.hasCompletedWork($0) && ($0["at"]?.number.map(\.isFinite) ?? false) }
      .map { (at: $0["at"]!.number!, len: rowLengthMs($0)) }
    let sorted = ticks.enumerated().sorted { $0.element.at < $1.element.at || ($0.element.at == $1.element.at && $0.offset < $1.offset) }.map(\.element)
    guard let first = sorted.first else { return now }
    var reach = first.at + first.len
    for t in sorted.dropFirst() {
      if t.at - t.len - reach > gap { break }
      reach = JS.max(reach, t.at + t.len)
    }
    return now - reach > gap ? reach : now
  }

  /// The saved workout a finished session becomes. `snapshotFor` gives a custom exercise's muscles.
  /// `keepOpen`: every exercise with a set kept, even one with nothing done ("Finish as logged"); otherwise only those
  /// with work.
  public static func buildCompletedWorkout(_ active: JSON?, end: Double, prs: [JSON] = [], snapshotFor: ((JSON) -> Obj?)? = nil, keepOpen: Bool = false) -> Obj {
    var entries: [JSON] = JS.arrayOf(active["entries"]).map { entry in
      var c: Obj = ["id": entry["id"] ?? .null, "sets": .array(JS.arrayOf(entry["sets"]).map { finishedRow($0, keepTime: keepOpen) })]
      if entry["id"] == nil { c["id"] = nil }
      let top = History.bestWeightForEntry(entry)
      c["topW"] = top != 0 && !top.isNaN ? .num(top) : .null
      c["target"] = JS.truthy(entry["target"]) ? entry["target"]! : .null
      if JS.truthy(entry["rid"]) { c["rid"] = entry["rid"] }
      if entry["noProg"] == .bool(true) { c["noProg"] = .bool(true) }
      if JS.truthy(entry["planned"]) { c["planned"] = entry["planned"] }
      if JS.truthy(entry["sg"]) { c["sg"] = entry["sg"] }
      if let snap = snapshotFor?(entry), !snap.isEmpty { c["muscleSnapshot"] = .object(snap) }
      let note = (JS.truthy(entry["note"]) ? JS.string(entry["note"]) : "").trimmingCharacters(in: .whitespacesAndNewlines)
      if !note.isEmpty {
        c["note"] = .string(note)
        if JS.truthy(entry["notePin"]) { c["notePin"] = .bool(true) }
      }
      return .object(c)
    }.filter { keepOpen ? !JS.arrayOf($0["sets"]).isEmpty : JS.arrayOf($0["sets"]).contains(where: WorkoutModel.hasCompletedWork) }
    entries = History.cleanupSg(entries)
    let sessionNote = (JS.truthy(active["note"]) ? JS.string(active["note"]) : "").trimmingCharacters(in: .whitespacesAndNewlines)
    let ri = active["routineIds"]
    let routineIds: [JSON] = !JS.isNullish(ri) ? (ri!.array ?? [ri!]) : JS.truthy(active["routineId"]) ? [active["routineId"]!] : []
    let allNoProg = !entries.isEmpty && entries.allSatisfy { $0["noProg"] == .bool(true) }
    var w: Obj = ["end": .num(end), "routineIds": .array(routineIds), "routineId": routineIds.first.map { JS.isNullish($0) ? .null : $0 } ?? .null,
                  "entries": .array(entries), "prs": .array(prs)]
    for k in ["id", "d", "start", "name", "bw"] { w[k] = active[k] }
    if allNoProg { w["excludeFromProgression"] = .bool(true) }
    if !sessionNote.isEmpty { w["note"] = .string(sessionNote) }
    return w
  }

  // MARK: 1RM (onerm.js)

  public static let repCap = 12.0, weightedRepCap = 15.0
  public static let formulas: [(String, @Sendable (Double, Double) -> Double)] = [
    ("epley", { w, r in w * (1 + r / 30) }),
    ("brzycki", { w, r in w * 36 / (37 - r) }),
    ("lombardi", { w, r in w * pow(r, 0.1) }),
    ("oconner", { w, r in w * (1 + r / 40) }),
    ("mayhew", { w, r in (w * 100) / (52.2 + 41.9 * exp(-0.055 * r)) }),
    ("wathan", { w, r in (w * 100) / (48.8 + 53.8 * exp(-0.075 * r)) }),
    ("lander", { w, r in (w * 100) / (101.3 - 2.67123 * r) }),
  ]
  static func formula(_ name: String) -> ((Double, Double) -> Double)? { formulas.first { $0.0 == name }?.1 }
  public static func formulaOf(_ S: JSON?) -> String {
    let f = S["oneRmFormula"]?.string
    return f == "weighted" || (f.map { formula($0) != nil } ?? false) ? f! : "epley"
  }
  static let rirPct: [Double] = [100, 95.5, 92.2, 89.2, 86.3, 83.7, 81.1, 78.6, 76.2, 73.9, 71.7, 69.5, 67.5, 65.5, 63.6]
  static func rirEstimate(_ w: Double, _ r: Double) -> Double {
    let idx = JS.int(JS.round(r), 1, rirPct.count) - 1
    return (w * 100) / rirPct[idx]
  }
  static let weights: [String: (a: Double, v: @Sendable (Double) -> Double)] = [
    "epley": (0.95, { $0 <= 6 ? 1 : JS.max(0.4, 1 - ($0 - 6) * 0.12) }),
    "brzycki": (1.10, { $0 <= 8 ? 1 : JS.max(0.3, 1 - ($0 - 8) * 0.18) }),
    "lombardi": (0.85, { $0 <= 5 ? 1 : JS.max(0.4, 1 - ($0 - 5) * 0.10) }),
    "oconner": (0.90, { $0 <= 6 ? 1 : JS.max(0.4, 1 - ($0 - 6) * 0.12) }),
    "mayhew": (0.95, { $0 <= 8 ? 1 : JS.max(0.5, 1 - ($0 - 8) * 0.10) }),
    "wathan": (0.90, { $0 <= 7 ? 1 : JS.max(0.4, 1 - ($0 - 7) * 0.12) }),
    "lander": (0.85, { $0 <= 7 ? 1 : JS.max(0.35, 1 - ($0 - 7) * 0.15) }),
    "rir": (1.00, { $0 <= 10 ? 1 : JS.max(0.4, 1 - ($0 - 10) * 0.15) }),
  ]
  public static func weightedEstimate(_ w: Double, _ r: Double) -> Double {
    var total = 0.0, wsum = 0.0
    for (name, fn) in formulas { let wt = weights[name]!.a * weights[name]!.v(r); total += fn(w, r) * wt; wsum += wt }
    let rw = weights["rir"]!.a * weights["rir"]!.v(r)
    total += rirEstimate(w, r) * rw; wsum += rw
    return total / wsum
  }

  public static func estimate1RM(_ w: JSON?, _ r: JSON?, _ formulaName: String = "epley", rir: JSON? = nil) -> Double? {
    let weight = JS.number(w), reps = JS.number(r)
    guard weight.isFinite, reps.isFinite, weight > 0, reps >= 1 else { return nil }
    let validRir = !JS.isNullish(rir) && JS.number(rir) >= 0
    if reps == 1 && (!validRir || JS.number(rir) == 0) { return JS.round(weight * 10) / 10 }
    if formulaName == "weighted" {
      let eff = validRir ? reps + JS.number(rir) : reps
      if eff > weightedRepCap { return nil }
      let est = weightedEstimate(weight, eff)
      return est.isFinite && est > 0 ? JS.round(est * 10) / 10 : nil
    }
    if reps > repCap { return nil }
    let fn = formula(formulaName) ?? formula("epley")!
    let est = reps == 1 ? weight : fn(weight, JS.round(reps))
    return est.isFinite && est > 0 ? JS.round(est * 10) / 10 : nil
  }

  /// The set with the best estimated 1RM in an entry: `{ est, w, r }`.
  public static func bestSetOf(_ entry: JSON?, _ formulaName: String = "epley") -> Obj? {
    if Exercises.isAssisted(JS.truthy(entry["id"]) ? .object(["id": entry["id"]!]) : entry) { return nil }
    var best: Obj? = nil
    for s in History.metricRowsForEntry(entry, .string("reps")) {
      let parts: [JSON?] = WorkoutModel.isSideSet(s) ? [s["sides"]["L"], s["sides"]["R"]].filter { $0["done"] == .bool(true) } : [s]
      for set in parts {
        let rir: JSON? = JS.isNullish(set["rir"]) ? nil : set["rir"]
        if let est = estimate1RM(set["w"], set["r"], formulaName, rir: rir), best == nil || est > JS.number(best!["est"]) {
          best = ["est": .num(est), "w": .num(JS.number(set["w"])), "r": .num(JS.round(JS.number(set["r"])))]
        }
      }
    }
    return best
  }

  public static func e1rmSeries(_ S: JSON?, _ exId: JSON?, _ formulaName: String? = nil, as: String? = nil) -> [Obj] {
    if Exercises.isAssisted(exId) { return [] }
    let f = formulaName ?? formulaOf(S)
    let meaning = `as` ?? Dumbbells.currentDbLoad(S, exId)
    var pts: [Obj] = []
    for w in JS.arrayOf(S["workouts"]) {
      var best: Obj? = nil
      for e in History.entriesForExercise(Dumbbells.workoutAs(w, exId, meaning), exId) {
        if let c = bestSetOf(e, f), best == nil || JS.number(c["est"]) > JS.number(best!["est"]) { best = c }
      }
      if let best {
        var p: Obj = ["t": .num(History.workoutAt(w)), "y": best["est"]!, "w": best["w"]!, "r": best["r"]!]
        p["d"] = w["d"]
        pts.append(p)
      }
    }
    return pts
  }

  public static func best1RM(_ S: JSON?, _ exId: JSON?, _ formulaName: String? = nil, as: String? = nil) -> Obj? {
    var best: Obj? = nil
    for p in e1rmSeries(S, exId, formulaName, as: `as` ?? Dumbbells.currentDbLoad(S, exId)) where best == nil || JS.number(p["y"]) > JS.number(best!["est"]) {
      var b: Obj = ["est": p["y"]!, "w": p["w"]!, "r": p["r"]!, "t": p["t"]!]
      b["d"] = p["d"]
      best = b
    }
    return best
  }

  /// A new best estimated 1RM in this entry: `{ est, w, r, prev }`, or nil.
  public static func is1RMRecord(_ S: JSON?, _ exId: JSON?, _ entry: JSON?, _ formulaName: String? = nil) -> Obj? {
    let f = formulaName ?? formulaOf(S)
    guard var now = bestSetOf(entry, f) else { return nil }
    let prev = best1RM(S, exId, f, as: Dumbbells.entryDbLoad(entry))
    guard prev == nil || JS.number(now["est"]) > JS.number(prev!["est"]) else { return nil }
    now["prev"] = prev?["est"] ?? .number(0)
    return now
  }
}
