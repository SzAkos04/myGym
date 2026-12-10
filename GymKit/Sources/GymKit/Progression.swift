import Foundation

/// Port of frontend/src/lib/progression.js (myGym): what you lift next. Linear, Greyskull LP, double and triple
/// progression, added time; stalls, deloads (Epley), bodyweight climbing reps then sets, assistance machines,
/// the dumbbells you own. The `why` lines are the web's own (translated where the screens show them).
/// Held to the JavaScript by Parity/progression.json — this is the code that must never be wrong mid-workout.
public enum Progression {
  public static let policies = ["off", "linear", "greyskull", "double", "triple", "time"]
  public static let policiesFor: [String: [String]] = [
    "reps": ["off", "linear", "greyskull", "double", "triple"], "time": ["off", "time"], "cardio": ["off"],
  ]
  public static let deloadFactor = 0.9
  public static let deloadAfter: [String: Double] = ["linear": 3, "greyskull": 1, "double": 3, "triple": 3, "time": 3]
  public static let deloadFactorMin = 0.5, deloadFactorMax = 0.95
  public static let defaultSecIncrement = 5.0
  public static let maxBwSets = 6.0
  public static let maxTripleSets = 10.0

  static func round1(_ v: Double) -> Double { JS.round(v * 10) / 10 }

  public static func isValidDeloadFactor(_ value: JSON?) -> Bool {
    let f = JS.number(value)
    return f.isFinite && f >= deloadFactorMin && f <= deloadFactorMax
  }
  public static func deloadFactorOf(_ cfg: JSON?) -> Double {
    isValidDeloadFactor(cfg["deloadFactor"]) ? JS.number(cfg["deloadFactor"]) : deloadFactor
  }

  public static func epley1RM(_ weight: JSON?, _ reps: JSON?) -> Double? {
    let w = JS.number(weight), r = JS.number(reps)
    guard w.isFinite, r.isFinite, w > 0, r >= 1 else { return nil }
    let result = w * (1 + r / 30)
    return result.isFinite && result > 0 ? round1(result) : nil
  }

  public static func deloadTarget1RM(_ weight: JSON?, _ reps: JSON?, _ factor: JSON? = nil, perSide: Bool = false) -> Double? {
    guard let base = epley1RM(weight, perSide ? .num(JS.number(reps) / 2) : reps) else { return nil }
    let f = factor.map { isValidDeloadFactor($0) ? JS.number($0) : deloadFactor } ?? deloadFactor
    return round1(base * f)
  }

  /// The load step: the exercise's own (cfg.inc), else its default.
  public static func weightIncrement(_ cfg: JSON?, _ unit: JSON?) -> Double {
    JS.truthy(cfg) && JS.gt(cfg["inc"], 0) ? JS.number(cfg["inc"]) : Exercises.defaultIncrement(cfg["id"], unit)
  }

  public static func policyFor(_ cfg: JSON?, _ routine: JSON?, _ mode: String? = nil) -> String {
    if Pyramid.isPyramid(cfg) { return "off" }
    let m = mode.flatMap { $0.isEmpty ? nil : $0 } ?? History.modeOf(JS.truthy(cfg) ? cfg : .object([:]))
    let allowed = policiesFor[m] ?? ["off"]
    let pick: JSON = JS.truthy(cfg) && JS.truthy(cfg["prog"]) ? cfg["prog"]! : JS.truthy(routine) && JS.truthy(routine["prog"]) ? routine["prog"]! : .string(m == "reps" ? "linear" : "off")
    return pick.string.flatMap { allowed.contains($0) ? $0 : nil } ?? "off"
  }

  public static func snapWeight(_ v: Double, _ step: Double) -> Double {
    if !(step > 0) { return round1(v) }
    return round1(JS.round(v / step) * step)
  }

  public static func addStep(_ w: JSON?, _ step: Double, _ inc: Double) -> Double {
    let v = JS.or0(w)
    let onGrid = inc > 0 && abs(v - JS.round(v / inc) * inc) <= 0.1
    let next = v + step
    return JS.max(0, onGrid ? snapWeight(next, inc) : round1(next))
  }

  public static func stepWeight(_ value: JSON?, _ step: Double, _ direction: Double) -> Double {
    addStep(.num(JS.or0(value)), direction * step, step)
  }

  public static func deloadTo(_ cur: Double, _ step: Double, _ factor: Double = deloadFactor) -> Double {
    var next = snapWeight(cur * factor, step)
    if next >= cur { next = snapWeight(cur - step, step) }
    return JS.max(step, next)
  }

  static func positiveGridAround(_ ideal: Double, _ step: Double, _ maxWeight: Double, _ strictLower: Bool) -> [Double] {
    guard ideal > 0, step > 0, maxWeight > 0 else { return [] }
    let low = (ideal / step).rounded(.down) * step, high = (ideal / step).rounded(.up) * step
    var values: [Double] = []
    for v in [low, high].map({ snapWeight($0, step) }) where !values.contains(v) { values.append(v) }
    return values.filter { $0 > 0 && $0 <= maxWeight + 1e-9 && (!strictLower || $0 < maxWeight - 1e-9) }.sorted()
  }

  /// The Epley deload: the weight and reps whose estimated 1RM is nearest `factor` × today's.
  public static func selectDeloadCandidate(currentWeight: JSON?, targetWeight: JSON?, targetReps: JSON?, step: Double,
                                           factor: JSON? = nil, reps: JSON?, repsMin: JSON?, perSide: Bool = false, owned: [Double]? = nil) -> Obj? {
    let current = JS.number(currentWeight), baseReps = JS.number(targetReps)
    let stride = perSide ? 2.0 : 1.0
    let upper = JS.max(stride, (baseReps / stride).rounded(.up) * stride)
    let range = JS.isNullish(repsMin) ? nil : RepRange.normalizeRepRange(reps, repsMin, stride: .number(stride))
    let top = range.map { JS.min(JS.number($0["reps"]), JS.max(JS.number($0["repsMin"]), upper)) } ?? upper
    let bottom = range.map { JS.number($0["repsMin"]) } ?? top
    var repValues: [Double] = []
    if top.isFinite, bottom.isFinite { var r = top; while r >= bottom { repValues.append(r); r -= stride } }
    let target1RM = deloadTarget1RM(targetWeight, .num(upper), factor ?? .number(deloadFactor), perSide: perSide)
    guard current > 0, let t1 = target1RM, !repValues.isEmpty, step > 0 else { return nil }

    struct C { let weight, reps, epley, error, repChange: Double; let fallback: Bool }
    var cands: [C] = []
    let e1 = { (w: Double, r: Double) -> Double in epley1RM(.num(w), .num(perSide ? r / 2 : r)) ?? 0 }
    for r in repValues {
      let ideal = t1 / (1 + (perSide ? r / 2 : r) / 30)
      let allowCurrent = !JS.isNullish(repsMin) && r < upper
      var grid = owned != nil ? Dumbbells.ownedAround(ideal, owned, current, !allowCurrent) : positiveGridAround(ideal, step, current, !allowCurrent)
      if allowCurrent && !grid.contains(current) { grid.append(current) }
      for w in grid { let e = e1(w, r); cands.append(C(weight: w, reps: r, epley: e, error: abs(e - t1), repChange: abs(r - upper), fallback: false)) }
    }
    if cands.isEmpty {
      for r in repValues { let e = e1(current, r); cands.append(C(weight: current, reps: r, epley: e, error: abs(e - t1), repChange: abs(r - upper), fallback: true)) }
    }
    // JavaScript's sort is stable: equal candidates keep their order.
    let best = cands.enumerated().min { a, b in
      let x = a.element, y = b.element
      if x.error != y.error { return x.error < y.error }
      if x.repChange != y.repChange { return x.repChange < y.repChange }
      if x.weight != y.weight { return x.weight > y.weight }
      if x.reps != y.reps { return x.reps > y.reps }
      return a.offset < b.offset
    }!.element
    return ["weight": .num(best.weight), "reps": .num(best.reps), "epley": .num(best.epley), "error": .num(best.error),
            "repChange": .num(best.repChange), "fallback": .bool(best.fallback), "target1RM": .num(t1),
            "factor": .num(deloadFactorOf(.object(["deloadFactor": factor ?? .number(deloadFactor)]))), "upper": .num(upper), "bottom": .num(bottom)]
  }

  /// What a plan asked for, stamped on a session's entries (#275).
  public static func plannedOf(_ cfg: JSON?) -> Obj {
    let c: JSON = JS.truthy(cfg) ? cfg! : .object([:])
    let mode = History.modeOf(c)
    var out: Obj = ["sets": .num(JS.max(1, JS.truthy(c["sets"]) ? JS.number(c["sets"]) : 1))]
    if mode == "reps" && JS.gt(c["reps"], 0) { out["reps"] = c["reps"] }
    if mode == "reps" && JS.gt(c["repsMin"], 0) { out["repsMin"] = c["repsMin"] }
    if mode == "time" && JS.gt(c["sec"], 0) { out["sec"] = c["sec"] }
    if mode == "reps" && JS.gt(c["setsMax"], 0) { out["setsMax"] = c["setsMax"] }
    if !JS.isNullish(c["weight"]) { out["weight"] = c["weight"] }
    return out
  }

  static func climbsReps(_ cfg: JSON?) -> Bool { History.isBw(cfg) || !Exercises.isLoadedEq(cfg["id"]) || Exercises.isAssisted(cfg) }
  static let planKeys = ["sets", "reps", "repsMin", "sec", "setsMax"]
  static func samePlan(_ a: JSON?, _ b: JSON?) -> Bool {
    planKeys.allSatisfy { k in (JS.isNullish(a[k]) ? JSON.null : a[k]!) == (JS.isNullish(b[k]) ? JSON.null : b[k]!) }
  }
  public static func planChanged(_ planned: JSON?, _ cfg: JSON?) -> Bool { JS.truthy(planned) && !samePlan(planned, .object(plannedOf(cfg))) }

  static func loadOf(_ entry: JSON?, _ sets: [JSON]) -> Double {
    let done = sets.filter { JS.truthy($0["done"]) }.map { JS.truthy($0["w"]) ? JS.number($0["w"]) : 0 }
    let byId: JSON? = JS.truthy(entry) && JS.truthy(entry["id"]) ? .object(["id": entry["id"]!]) : entry
    if !Exercises.isAssisted(byId) { return JS.max([0] + done) }
    let loaded = done.filter { $0 > 0 }
    return loaded.isEmpty ? 0 : JS.min(loaded)
  }

  /// `arr.slice(0, end)` with JavaScript's handling of a fractional or NaN end.
  static func slice(_ a: [JSON], _ end: Double) -> [JSON] {
    if end.isNaN { return [] }
    let e = end >= 0 ? Swift.min(Double(a.count), end.rounded(.towardZero)) : Swift.max(0, Double(a.count) + end.rounded(.towardZero))
    return Array(a.prefix(Int(e)))
  }

  /// One logged session read back against its target: did it make it, and what was lifted.
  public static func readSession(_ entry: JSON?, _ fallback: JSON?) -> Obj {
    let target: JSON = JS.truthy(entry) && JS.truthy(entry["target"]) ? entry["target"]! : JS.truthy(fallback) ? fallback! : .object([:])
    var withId = JS.objectOf(target); withId["id"] = JS.truthy(entry) ? entry["id"] : entry
    let mode = History.modeOf(.object(withId))
    let logged = JS.arrayOf(JS.truthy(entry) ? entry["sets"] : nil).filter { !WorkoutModel.isWarmupRow($0) }
    let hasOwnTarget = JS.truthy(entry) && JS.truthy(entry["target"])
    let rowGoals: [Double]? = mode == "reps" && hasOwnTarget && !(target["rowReps"]?.array?.isEmpty ?? true)
      ? target["rowReps"]!.array!.map { JS.max(0, JS.or0($0)) } : nil
    let plannedRows: Double = rowGoals.map { Double($0.count) } ?? (JS.truthy(target["sets"]) ? JS.number(target["sets"]) : Double(logged.count))
    let planned = mode == "time" && History.isPerSide(target) ? plannedRows * 2 : plannedRows
    let enough = Double(logged.count) >= planned
    let sets = hasOwnTarget ? slice(logged, JS.max(1, planned)) : logged
    if mode == "time" {
      let goal: JSON = JS.truthy(target["sec"]) ? target["sec"]! : .number(0)
      let held: [JSON] = sets.map { JS.truthy($0["done"]) ? (JS.truthy($0["sec"]) ? $0["sec"]! : .number(0)) : .number(0) }
      let g = JS.number(goal)
      return ["mode": .string(mode), "target": target, "goal": goal, "held": .array(held), "weight": .num(loadOf(entry, sets)),
              "best": .num(JS.max([0] + held.map(JS.number))),
              "ok": .bool(g > 0 && enough && !held.isEmpty && held.allSatisfy { JS.number($0) >= g })]
    }
    let goal: JSON = rowGoals.map { .num(JS.max($0)) } ?? (JS.truthy(target["reps"]) ? target["reps"]! : .number(0))
    let step = hasOwnTarget ? JS.or0(entry["target"]["backoffStep"]) : 0
    let top = step > 0 && !sets.isEmpty ? JS.or0(sets[0]["w"]) : 0
    let heavyEnough = { (s: JSON, k: Int) in !(top > 0) || k == 0 || JS.or0(s["w"]) >= Backoff.backoffAt(.num(top), Double(k), .num(step)) - 0.05 }
    let reps: [JSON] = sets.enumerated().map { k, s in JS.truthy(s["done"]) && heavyEnough(s, k) ? (JS.truthy(s["r"]) ? s["r"]! : .number(0)) : .number(0) }
    let g = JS.number(goal)
    let ok = g > 0 && enough && !reps.isEmpty && reps.enumerated().allSatisfy { k, r in
      JS.number(r) >= (rowGoals.map { k < $0.count ? $0[k] : g } ?? g)
    }
    return ["mode": .string(mode), "target": target, "goal": goal, "reps": .array(reps), "weight": .num(loadOf(entry, sets)),
            "count": .num(Double(reps.count)), "low": .num(reps.isEmpty ? 0 : JS.min(reps.map(JS.number))),
            "amrap": reps.last ?? .number(0), "ok": .bool(ok)]
  }

  /// Every counting session of an exercise, oldest first; a routine's own first (#216).
  public static func sessionsFor(_ S: JSON?, _ exId: JSON?, _ fallback: JSON?, _ rid: JSON? = nil) -> [Obj] {
    if JS.truthy(rid) { let own = sessionsIn(S, exId, fallback, rid); if !own.isEmpty { return own } }
    return sessionsIn(S, exId, fallback, nil)
  }

  static func sessionsIn(_ S: JSON?, _ exId: JSON?, _ fallback: JSON?, _ rid: JSON?) -> [Obj] {
    var out: [Obj] = []
    for w in JS.arrayOf(S["workouts"]) {
      guard let entry = JS.arrayOf(w["entries"]).first(where: { e in JS.truthy(e) && e["id"] == exId && (!JS.truthy(rid) || History.entryRoutineId(w, e) == rid) }),
            !History.entryExcluded(w, entry),
            JS.arrayOf(entry["sets"]).contains(where: { JS.truthy($0["done"]) && !WorkoutModel.isWarmupRow($0) }) else { continue }
      var o: Obj = [:]
      o["d"] = w["d"]
      let slot = History.entryRoutineId(w, entry)
      if JS.truthy(slot) { o["rid"] = slot }
      if JS.truthy(entry["planned"]) { o["planned"] = entry["planned"] }
      for (k, v) in readSession(entry, fallback) { o[k] = v }
      out.append(o)
    }
    return out
  }

  public static func tripleSetsOf(_ cfg: JSON?) -> (setsMin: Double, setsMax: Double) {
    let a = JS.round(JS.number(cfg["sets"]))
    let setsMin = JS.max(1, a.isNaN || a == 0 ? 1 : a)
    let b = JS.round(JS.number(cfg["setsMax"]))
    let setsMax = JS.max(setsMin, JS.min(maxTripleSets, b.isNaN || b == 0 ? setsMin : b))
    return (setsMin, setsMax)
  }

  static func tripleRowsOf(_ session: Obj?, _ setsMin: Double, _ setsMax: Double, _ range: Obj) -> [Double] {
    if let own = session?["target"]["rowReps"]?.array, !own.isEmpty { return own.map { JS.max(0, JS.or0($0)) } }
    let st = session?["target"]["sets"]
    let n = JS.min(setsMax, JS.max(setsMin, JS.truthy(st) ? JS.number(st) : setsMin))
    let tr = session?["target"]["reps"], goal = session?["goal"]
    let want = JS.truthy(tr) ? JS.number(tr) : JS.truthy(goal) ? JS.number(goal) : JS.number(range["repsMin"])
    let reps = JS.min(JS.number(range["reps"]), JS.max(JS.number(range["repsMin"]), want))
    return Array(repeating: reps, count: JS.int(n, 0, History.maxRows))
  }

  static func tripleActive(_ session: Obj) -> Double {
    let rows = session["target"]["rowReps"]?.array
    let reps = JS.arrayOf(session["reps"])
    let at = { (k: Int) -> Double in k < reps.count && JS.truthy(reps[k]) ? JS.number(reps[k]) : 0 }
    guard let rows, !rows.isEmpty else { return JS.truthy(session["low"]) ? JS.number(session["low"]) : 0 }
    if rows.allSatisfy({ $0 == rows[0] }) { return JS.min(rows.indices.map(at)) }
    return at(rows.count - 1)
  }

  static func sameRows(_ a: Obj, _ b: Obj) -> Bool {
    let x = a["target"]["rowReps"], y = b["target"]["rowReps"]
    return (JS.truthy(x) ? x! : .null) == (JS.truthy(y) ? y! : .null)
  }

  /// How many sessions in a row, counting back, missed without any progress.
  public static func stallCount(_ sessions: [Obj], _ policy: String) -> Double {
    var n = 0.0
    let weight = { (i: Int) in sessions[i]["weight"] }
    var i = sessions.count - 1
    while i >= 0 {
      defer { i -= 1 }
      if JS.truthy(sessions[i]["ok"]) { break }
      if i < sessions.count - 1 && weight(i) != weight(i + 1) { break }
      if i < sessions.count - 1, JS.truthy(sessions[i]["planned"]), JS.truthy(sessions[i + 1]["planned"]), !samePlan(sessions[i]["planned"], sessions[i + 1]["planned"]) { break }
      if policy == "double" {
        var run: [Double] = []
        var j = i - 1
        while j >= 0 && weight(j) == weight(i) { run.append(JS.number(sessions[j]["low"])); j -= 1 }
        if !run.isEmpty && JS.number(sessions[i]["low"]) > JS.max(run) { break }
      }
      if policy == "triple" {
        var run: [Double] = []
        var j = i - 1
        while j >= 0 && weight(j) == weight(i) && sameRows(sessions[j], sessions[i]) { run.append(tripleActive(sessions[j])); j -= 1 }
        if !run.isEmpty && tripleActive(sessions[i]) > JS.max(run) { break }
      }
      n += 1
    }
    return n
  }

  // MARK: the next prescription

  static func why(_ s: String, _ args: JSON...) -> JSON { .array([.string(s)] + args) }

  /// What the next session of this exercise should be, and why. `{ policy, kind: off|first|up|hold|deload, weight?, reps?, sets?, sec?, rowReps?, why }`
  public static func nextPrescription(_ S: JSON?, _ cfg: JSON?, _ routine: JSON?) -> Obj {
    let mode = History.modeOf(cfg)
    let policy = policyFor(cfg, routine, mode)
    let unit: JSON = JS.truthy(S["unit"]) ? S["unit"]! : .string("kg")
    let inc = mode == "time" ? (JS.gt(cfg["inc"], 0) ? JS.number(cfg["inc"]) : defaultSecIncrement) : weightIncrement(cfg, unit)
    if policy == "off" { return ["policy": .string(policy), "kind": .string("off")] }
    let P: JSON = .string(policy)
    let assisted = Exercises.isAssisted(cfg)
    let owned = mode == "reps" && !assisted ? Dumbbells.ownedWeightsFor(S, cfg) : nil
    let harder = { (weight: Double, step: Double) -> Double in
      assisted ? JS.max(0, addStep(.num(weight), -step, inc))
        : owned != nil ? (Dumbbells.ownedUp(owned, .num(weight), step > inc ? 2 : 1) ?? weight)
        : addStep(.num(weight), step, inc)
    }
    let easier = { (weight: Double) -> Double in
      assisted ? addStep(.num(weight), inc, inc) : owned != nil ? Dumbbells.ownedDeload(owned, weight, deloadFactor) : deloadTo(weight, inc)
    }
    let topped = { (weight: Double) in owned != nil && Dumbbells.ownedUp(owned, .num(weight)) == nil }
    let toppedOut = { (weight: Double, extra: Obj) -> Obj in
      var o: Obj = ["policy": P, "kind": .string("hold"), "weight": .num(weight)]
      for (k, v) in extra { o[k] = v }
      o["why"] = why("You’ve outgrown the rack: {0} {1} is your heaviest dumbbell, so the weight stays.", .num(weight), unit)
      return o
    }
    let sessions = sessionsFor(S, cfg["id"], cfg, routine["id"]).filter { $0["mode"] == .string(mode) }
    let triple = policy == "triple" && mode == "reps"
    let range3 = triple ? RepRange.normalizeRepRange(JS.truthy(cfg["reps"]) ? cfg["reps"] : .number(10), cfg["repsMin"], stride: .number(History.repStep(cfg))) : nil
    let sets3 = triple ? tripleSetsOf(cfg) : nil
    let startRows = { (reps: Double) -> JSON in .array(Array(repeating: JSON.num(reps), count: Int(sets3!.setsMin))) }
    let r3min = range3.map { JS.number($0["repsMin"]) } ?? 0, r3max = range3.map { JS.number($0["reps"]) } ?? 0

    guard let last = sessions.last else {
      if triple {
        return ["policy": P, "kind": .string("first"), "reps": .num(r3min), "sets": .num(sets3!.setsMin), "rowReps": startRows(r3min),
                "why": why("Nothing logged yet, so this session sets the baseline.")]
      }
      return ["policy": P, "kind": .string("first"), "why": why("Nothing logged yet, so this session sets the baseline.")]
    }
    let lastWeight = JS.number(last["weight"]), lastLow = JS.number(last["low"])
    let lastGoal = last["goal"]
    let step = History.repStep(cfg)

    let borrowed = JS.truthy(routine["id"]) && last["rid"] != routine["id"]
    if JS.truthy(last["planned"]) ? planChanged(last["planned"], cfg) : borrowed {
      let w = borrowed ? why("First time in this routine, so starting from its own target.") : why("Plan changed, so starting from your new target.")
      let plannedWeight = JS.isNullish(last["planned"]["weight"]) ? JSON.null : last["planned"]["weight"]!
      let set: Obj? = JS.gt(cfg["weight"], 0) && JS.truthy(last["planned"]) && plannedWeight != cfg["weight"] ? ["weight": cfg["weight"]!] : nil
      if mode == "time" {
        var o: Obj = ["policy": P, "kind": .string("hold"), "why": w]
        for (k, v) in set ?? [:] { o[k] = v }
        o["sec"] = JS.truthy(cfg["sec"]) ? cfg["sec"] : JS.truthy(lastGoal) ? lastGoal : nil
        return o
      }
      if set == nil && lastWeight <= 0 && climbsReps(cfg) {
        var o: Obj = ["policy": P, "kind": .string("hold"), "weight": .number(0), "why": w]
        o["reps"] = JS.truthy(cfg["reps"]) ? cfg["reps"] : nil
        return o
      }
      let held: Obj = set ?? (lastWeight > 0 ? ["weight": .num(lastWeight)] : JS.gt(cfg["weight"], 0) ? ["weight": cfg["weight"]!] : [:])
      var o: Obj = ["policy": P, "kind": .string("hold"), "why": w]
      for (k, v) in held { o[k] = v }
      if triple {
        let aim = set != nil ? r3min : JS.min(r3max, JS.max(r3min, lastLow + step))
        o["reps"] = .num(aim); o["sets"] = .num(sets3!.setsMin); o["rowReps"] = startRows(aim)
        return o
      }
      if policy == "double" {
        let range = RepRange.normalizeRepRange(JS.truthy(cfg["reps"]) ? cfg["reps"] : JS.truthy(lastGoal) ? lastGoal : .number(10), cfg["repsMin"], stride: .number(step))
        let lo = JS.number(range["repsMin"]), hi = JS.number(range["reps"])
        o["reps"] = .num(set != nil ? lo : JS.min(hi, JS.max(lo, lastLow + step)))
        return o
      }
      o["reps"] = JS.truthy(cfg["reps"]) ? cfg["reps"] : nil
      return o
    }

    let stalls = stallCount(sessions, policy)
    let deloadAt = deloadAfter[policy] ?? 3
    if mode == "time" {
      let base = JS.truthy(lastGoal) ? JS.number(lastGoal) : JS.truthy(cfg["sec"]) ? JS.number(cfg["sec"]) : 0
      if JS.truthy(last["ok"]) {
        return ["policy": P, "kind": .string("up"), "sec": .num(base + inc), "why": why("Held every set for the full time. Target goes up by {0}s.", .num(inc))]
      }
      if stalls >= deloadAt {
        let sec = deloadTo(base, 5)
        return ["policy": P, "kind": .string("deload"), "sec": .num(sec), "why": why("Short {0} sessions in a row. Back off to {1}s and build up again.", .num(stalls), .num(sec))]
      }
      var o: Obj = ["policy": P, "kind": .string("hold"), "why": why("Came up short last time. Same target again.")]
      o["sec"] = JS.truthy(lastGoal) ? lastGoal : cfg["sec"]
      return o
    }

    let w = lastWeight
    if w <= 0 && climbsReps(cfg) {
      let goal = JS.truthy(lastGoal) ? JS.number(lastGoal) : JS.truthy(cfg["reps"]) ? JS.number(cfg["reps"]) : 0
      let planSets = JS.max(1, JS.truthy(cfg["sets"]) ? JS.number(cfg["sets"]) : 1)
      let ts = last["target"]["sets"]
      let reached = JS.truthy(last["planned"]) ? JS.max(planSets, JS.truthy(last["target"]) && JS.truthy(ts) ? JS.number(ts) : 0) : planSets
      let keep: Obj = reached > planSets ? ["sets": .num(reached)] : [:]
      if !JS.truthy(last["ok"]) || goal <= 0 {
        var o: Obj = ["policy": P, "kind": .string("hold"), "weight": .number(0), "why": why("Bodyweight: same target again until every set is clean.")]
        o["reps"] = goal != 0 && !goal.isNaN ? .num(goal) : nil
        for (k, v) in keep { o[k] = v }
        return o
      }
      let top = JS.gt(cfg["repsMax"], 0) ? JS.number(cfg["repsMax"]) : 0
      if top > 0 && goal >= top {
        let sets = reached + 1
        let bottom = JS.max(1, JS.min(JS.truthy(cfg["reps"]) ? JS.number(cfg["reps"]) : top, top))
        if sets <= maxBwSets {
          return ["policy": P, "kind": .string("up"), "weight": .number(0), "reps": .num(bottom), "sets": .num(sets),
                  "why": why("{0} reps in every set! Add a set and go back to {1}.", .num(goal), .num(bottom))]
        }
        var o: Obj = ["policy": P, "kind": .string("hold"), "weight": .number(0), "reps": .num(goal),
                      "why": why("{0} sets of {1}. Time to add weight or try a harder variation.", .num(sets - 1), .num(goal))]
        for (k, v) in keep { o[k] = v }
        return o
      }
      let next = goal + step
      var o: Obj = ["policy": P, "kind": .string("up"), "weight": .number(0), "reps": .num(next),
                    "why": why("Bodyweight: every rep last time, so go for {0} this time.", .num(next))]
      for (k, v) in keep { o[k] = v }
      return o
    }
    if w <= 0 {
      var o: Obj = ["policy": P, "kind": .string("hold"), "why": why("No weight logged last time. Enter what you lift and progression takes it from there.")]
      if JS.gt(cfg["weight"], 0) { o["weight"] = cfg["weight"] }
      return o
    }

    let epleyDeload = { () -> Obj? in
      if assisted { return nil }
      if mode != "reps" || (policy != "linear" && policy != "double") { return nil }
      let previous = JS.objectOf(JS.truthy(last["target"]) ? last["target"] : nil)
      var target = JS.objectOf(cfg)
      for (k, v) in previous { target[k] = v }
      let pick = { (a: JSON?, b: JSON?) -> JSON? in JS.isNullish(a) ? b : a }
      target["weight"] = pick(previous["weight"], cfg["weight"])
      target["reps"] = pick(previous["reps"], cfg["reps"])
      target["repsMin"] = pick(previous["repsMin"], cfg["repsMin"])
      target["sets"] = pick(cfg["sets"], previous["sets"])
      target["bodyweight"] = pick(previous["bodyweight"], cfg["bodyweight"])
      target["side"] = pick(previous["side"], cfg["side"])
      target["intensifier"] = pick(previous["intensifier"], cfg["intensifier"])
      let t: JSON = .object(target)
      if History.isBw(t) || t["intensifier"]["type"] == .string("restpause") { return nil }
      guard let c = selectDeloadCandidate(currentWeight: .num(w), targetWeight: t["weight"], targetReps: t["reps"], step: inc,
                                          factor: .num(deloadFactorOf(cfg)), reps: t["reps"], repsMin: policy == "double" ? t["repsMin"] : nil,
                                          perSide: History.isPerSide(t), owned: owned) else { return nil }
      let cw = JS.number(c["weight"])
      var o: Obj = ["policy": P, "kind": .string("deload"), "weight": c["weight"]!, "reps": c["reps"]!,
                    "target1RM": c["target1RM"]!, "deloadFactor": c["factor"]!]
      o["sets"] = t["sets"]
      o["why"] = cw >= w
        ? why("Stuck for {0} sessions. Hold {1} {2} and use {3} reps.", .num(stalls), c["weight"]!, unit, c["reps"]!)
        : why("Stuck for {0} sessions. Epley deload to {1} {2} for {3} reps.", .num(stalls), c["weight"]!, unit, c["reps"]!)
      return o
    }

    if triple {
      let top = r3max, bottom = r3min
      let (setsMin, setsMax) = sets3!
      let rows = tripleRowsOf(last, setsMin, setsMax, range3!)
      let out = { (kind: String, weight: Double, next: [Double], w: JSON) -> Obj in
        var o: Obj = ["policy": P, "kind": .string(kind), "weight": .num(weight), "sets": .num(Double(next.count)), "rowReps": .array(next.map(JSON.num)), "why": w]
        o["reps"] = next.first.map(JSON.num)
        return o
      }
      let start = Array(repeating: bottom, count: Int(setsMin))
      if stalls >= deloadAt {
        var dw: Double? = nil
        if !assisted {
          let perSide = History.isPerSide(cfg)
          let t1 = deloadTarget1RM(.num(w), .num(JS.max(rows)), .num(deloadFactorOf(cfg)), perSide: perSide)
          let ideal = t1.map { $0 / (1 + (perSide ? bottom / 2 : bottom) / 30) }
          let grid = ideal.map { positiveGridAround($0, inc, w, true) } ?? []
          if let ideal, var best = grid.first {
            for b in grid.dropFirst() where abs(b - ideal) < abs(best - ideal) { best = b }
            dw = best
          }
        }
        let d = dw ?? easier(w)
        return out("deload", d, start, assisted
          ? why("Stuck for {0} sessions. Back to {1} {2} of help, start again at {3} sets of {4}.", .num(stalls), .num(d), unit, .num(setsMin), .num(bottom))
          : why("Stuck for {0} sessions. Deload to {1} {2} and start again at {3} sets of {4}.", .num(stalls), .num(d), unit, .num(setsMin), .num(bottom)))
      }
      if !JS.truthy(last["ok"]) {
        return out("hold", w, rows, stalls == 0
          ? why("Short of the target, but more reps than before. Same sets and reps again.")
          : why("Missed reps last time. Same sets and reps again ({0} of {1} to go).", .num(deloadAt - stalls), .num(deloadAt)))
      }
      let lastReps = JS.arrayOf(last["reps"])
      let got = rows.enumerated().map { k, r in JS.min(top, JS.max(r, k < lastReps.count && JS.truthy(lastReps[k]) ? JS.number(lastReps[k]) : 0)) }
      let climb = { (v: Double) in JS.min(top, JS.max(bottom, v + step)) }
      let n = got.count
      let baseLow = JS.min(Array(got.prefix(Swift.min(n, JS.int(setsMin, 0, History.maxRows)))))
      if Double(n) <= setsMin && baseLow < top {
        let aim = climb(baseLow)
        return out("hold", w, Array(repeating: aim, count: JS.int(JS.max(Double(n), setsMin), 0, History.maxRows)), why("Same weight, aim for {0} reps in every set.", .num(aim)))
      }
      let active = got.last ?? .nan
      if Double(n) > setsMin && active < top {
        let aim = climb(active)
        return out("hold", w, Array(repeating: top, count: n - 1) + [aim], why("Same weight, aim for {0} reps on the last set.", .num(aim)))
      }
      if Double(n) < setsMax {
        return out("up", w, Array(repeating: top, count: n) + [bottom], why("{0} reps in every set! Add a set at {1} reps.", .num(top), .num(bottom)))
      }
      return out("up", harder(w, inc), start, assisted
        ? why("Top of the range on all {0} sets. {1} {2} less help, back to {3} sets of {4}.", .num(Double(n)), .num(inc), unit, .num(setsMin), .num(bottom))
        : why("Top of the range on all {0} sets. {1} {2} more, back to {3} sets of {4}.", .num(Double(n)), .num(inc), unit, .num(setsMin), .num(bottom)))
    }

    if policy == "double" {
      let range = RepRange.normalizeRepRange(JS.truthy(cfg["reps"]) ? cfg["reps"] : JS.truthy(lastGoal) ? lastGoal : .number(10), cfg["repsMin"], stride: .number(step))
      let top = JS.number(range["reps"]), bottom = JS.number(range["repsMin"])
      if JS.truthy(last["ok"]) && lastLow >= top {
        if topped(w) { return toppedOut(w, ["reps": .num(top)]) }
        let up = harder(w, inc)
        let by = owned != nil ? JS.round((up - w) * 100) / 100 : inc
        return ["policy": P, "kind": .string("up"), "weight": .num(up), "reps": .num(bottom), "why": assisted
          ? why("Top of the rep range in every set. {0} {1} less help, back to {2} reps.", .num(inc), unit, .num(bottom))
          : why("Top of the rep range in every set. {0} {1} more, back to {2} reps.", .num(by), unit, .num(bottom))]
      }
      if stalls >= deloadAt {
        if let selected = epleyDeload() { return selected }
        let dw = easier(w)
        return ["policy": P, "kind": .string("deload"), "weight": .num(dw), "reps": .num(bottom), "why": assisted
          ? why("Stuck for {0} sessions. Back to {1} {2} of help, then build up again.", .num(stalls), .num(dw), unit)
          : why("Stuck for {0} sessions. Deload to {1} {2}.", .num(stalls), .num(dw), unit)]
      }
      let aim = JS.min(top, JS.max(bottom, lastLow + step))
      return ["policy": P, "kind": .string("hold"), "weight": .num(w), "reps": .num(aim), "why": why("Same weight, aim for {0} reps this time.", .num(aim))]
    }

    if JS.truthy(last["ok"]) {
      let goal = JS.number(lastGoal)
      let dbl = policy == "greyskull" && goal > 0 && JS.number(last["amrap"]) >= goal * 2
      if topped(w) { return toppedOut(w, [:]) }
      let up = harder(w, dbl ? inc * 2 : inc)
      let st = owned != nil ? JS.round((up - w) * 100) / 100 : dbl ? inc * 2 : inc
      return ["policy": P, "kind": .string("up"), "weight": .num(up), "why": dbl
        ? why("Last set hit {0} reps, twice the target! Take a double jump of {1} {2}.", last["amrap"] ?? .null, .num(st), unit)
        : assisted ? why("Every rep last time. {0} {1} less help.", .num(st), unit) : why("Every rep last time. {0} {1} more.", .num(st), unit)]
    }
    if stalls >= deloadAt {
      if let selected = epleyDeload() { return selected }
      let dw = easier(w)
      return ["policy": P, "kind": .string("deload"), "weight": .num(dw), "why": assisted
        ? why("Missed reps. {0} {1} of help while you build back up.", .num(dw), unit)
        : stalls > 1
          ? why("Missed reps {0} sessions running. Reset to {1} {2} and work back up.", .num(stalls), .num(dw), unit)
          : why("Missed reps. Reset to {0} {1} and work back up.", .num(dw), unit)]
    }
    return ["policy": P, "kind": .string("hold"), "weight": .num(w),
            "why": why("Missed reps last time. Same weight again ({0} of {1} to go).", .num(deloadAt - stalls), .num(deloadAt))]
  }

  /// The prescription written onto a freshly built entry's open rows (warm-ups re-ramped toward it).
  public static func applyPrescription(_ sets: [JSON], _ p: Obj?, step: JSON? = nil, floor: JSON? = nil) -> [JSON] {
    guard let p, p["kind"] != .string("off"), !(p["kind"] == .string("first") && !JS.truthy(p["rowReps"])) else { return sets }
    let has = { (k: String) in !JS.isNullish(p[k]) }
    var out: [JSON] = sets.map { s in
      if JS.truthy(s["done"]) { return s }
      if WorkoutModel.isWarmupRow(s) {
        if has("reps") && !JS.isNullish(s["r"]) { var o = JS.objectOf(s); o["r"] = p["reps"]; return .object(o) }
        if has("sec") && !JS.isNullish(s["sec"]) { var o = JS.objectOf(s); o["sec"] = p["sec"]; return .object(o) }
        return s
      }
      if WorkoutModel.isSideSet(s) {
        var sides: Obj = [:]
        for key in ["L", "R"] {
          let row = s["sides"][key]
          if JS.truthy(row["done"]) { sides[key] = row ?? .null; continue }
          var o = JS.objectOf(row)
          if has("weight") { o["w"] = p["weight"] }
          if has("reps") { o["r"] = .num(JS.number(p["reps"]) / 2) }
          sides[key] = .object(o)
        }
        var o = JS.objectOf(s); o["sides"] = .object(sides)
        return .object(WorkoutModel.syncSideAggregate(.object(o)))
      }
      var o = JS.objectOf(s)
      if has("weight") { o["w"] = p["weight"] }
      if has("reps") { o["r"] = p["reps"] }
      if has("sec") { o["sec"] = p["sec"] }
      return .object(o)
    }
    let workRows = out.filter { !WorkoutModel.isWarmupRow($0) }
    if JS.number(p["sets"]) > Double(workRows.count) {
      guard let seed = workRows.last else { return History.rerampWarmups(out, step: step, floor: floor) }
      var plain = JS.objectOf(seed); plain["drops"] = nil; plain["clusters"] = nil; plain["done"] = .bool(false)
      let target = JS.number(p["sets"])
      while Double(out.filter { !WorkoutModel.isWarmupRow($0) }.count) < target {
        if WorkoutModel.isSideSet(seed) {
          var row: Obj = [:]
          row["w"] = has("weight") ? p["weight"] : seed["w"]
          row["r"] = has("reps") ? p["reps"] : seed["r"]
          out.append(.object(WorkoutModel.makeSideSet(.object(row))))
        } else {
          out.append(.object(plain))
        }
      }
    }
    if let rowReps = p["rowReps"]?.array {
      var k = -1
      for i in out.indices {
        if WorkoutModel.isWarmupRow(out[i]) { continue }
        k += 1
        let r: JSON? = k < rowReps.count ? rowReps[k] : nil
        if JS.truthy(out[i]["done"]) || !JS.gt(r, 0) { continue }
        if WorkoutModel.isSideSet(out[i]) {
          var sides: Obj = [:]
          for key in ["L", "R"] {
            let sd = out[i]["sides"][key]
            if JS.truthy(sd["done"]) { sides[key] = sd ?? .null } else { var o = JS.objectOf(sd); o["r"] = .num(JS.number(r) / 2); sides[key] = .object(o) }
          }
          var o = JS.objectOf(out[i]); o["sides"] = .object(sides)
          out[i] = .object(WorkoutModel.syncSideAggregate(.object(o)))
        } else {
          var o = JS.objectOf(out[i]); o["r"] = r; out[i] = .object(o)
        }
      }
    }
    return History.rerampWarmups(out, step: step, floor: floor)
  }
}
