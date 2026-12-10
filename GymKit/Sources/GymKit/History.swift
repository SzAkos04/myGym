import Foundation

/// Port of the logic in frontend/src/lib/history.js (myGym) that a workout needs: how an exercise is logged,
/// "last time", building a session's rows (warm-up ramp, pyramids, per side, intensifiers), the row edits of
/// the workout screen, volume and the best weight. Display strings (setLabel, exLine) come with the screens.
/// Held to the JavaScript by Parity/history.json.
public enum History {
  /// The fork's build switches analysis off (vite.config.js FORK_OFF); the parity tests run with it on, like the web's.
  nonisolated(unsafe) public static var analysis = false

  // MARK: modes and flags

  /// When a workout happened, as epoch ms: its start, else noon on its calendar day; NaN without either.
  public static func workoutAt(_ w: JSON?) -> Double {
    if let s = w["start"]?.number, s.isFinite { return s }
    guard let day = w["d"]?.string, isDay(day) else { return .nan }
    return Dates.noon(day).map { $0.timeIntervalSince1970 * 1000 } ?? .nan
  }
  static func isDay(_ s: String) -> Bool {
    let u = Array(s.utf8)
    guard u.count == 10, u[4] == 45, u[7] == 45 else { return false }
    return u.enumerated().allSatisfy { $0.offset == 4 || $0.offset == 7 || (48...57).contains($0.element) }
  }

  public static func modeOf(_ cfg: JSON?) -> String {
    let m = JS.truthy(cfg) ? cfg["mode"] : nil
    if let s = m?.string, s == "reps" || s == "time" || s == "cardio" { return s }
    return Exercises.isCardio(JS.truthy(cfg) ? cfg["id"] : cfg) ? "cardio" : "reps"
  }
  public static func isTimed(_ cfg: JSON?) -> Bool { modeOf(cfg) == "time" }
  public static func isBw(_ cfg: JSON?) -> Bool {
    JS.truthy(cfg) && !JS.isNullish(cfg["bodyweight"]) ? JS.truthy(cfg["bodyweight"]) : Exercises.isBodyweightEq(JS.truthy(cfg) ? cfg["id"] : cfg)
  }
  public static func isPerSide(_ cfg: JSON?) -> Bool { JS.truthy(cfg) && JS.truthy(cfg["side"]) }
  public static func sideReps(_ reps: JSON?) -> Double { (JS.truthy(reps) ? JS.number(reps) : 0) / 2 }
  public static func repStep(_ cfg: JSON?) -> Double { isPerSide(cfg) ? 2 : 1 }
  public static func setsFromRows(_ cfg: JSON?, _ rows: JSON?) -> Double {
    let n = JS.max(0, JS.or0(rows))
    return modeOf(cfg) == "time" && isPerSide(cfg) ? (n / 2).rounded(.up) : n
  }

  /// mm:ss for a work duration.
  public static func fmtSec(_ sec: JSON?) -> String {
    let n = JS.int(JS.round(JS.or0(sec)), 0, 1_000_000_000)
    return "\(n / 60):" + (n % 60 < 10 ? "0" : "") + "\(n % 60)"
  }

  // MARK: effort

  public struct Effort: Sendable { public let field: String, step: Double, min: Double, max: Double }
  public static let effort: [String: Effort] = [
    "rir": Effort(field: "rir", step: 0.5, min: 0, max: 10),
    "rpe": Effort(field: "rpe", step: 0.5, min: 6, max: 10),
  ]
  /// One tap of an effort stepper; nil is "nothing logged".
  public static func stepEffort(_ kind: String, _ cur: Double?, _ dir: Double) -> Double? {
    guard let e = effort[kind] else { return cur }
    guard let cur else { return dir < 0 ? nil : e.min }
    let n = JS.round((cur + dir * e.step) * 100) / 100
    if dir < 0 && n < e.min { return nil }
    return dir > 0 ? JS.min(e.max, n) : JS.max(e.min, n)
  }
  public static func capEffort(_ kind: String, _ v: Double?) -> Double? {
    guard let v, let e = effort[kind] else { return v }
    return JS.min(e.max, v)
  }
  /// Which scale a profile logs: 'none' | 'rir' | 'rpe'.
  public static func effortOf(_ S: JSON?) -> String {
    if !analysis { return "none" }
    let e = JS.truthy(S) ? S["effort"] : nil
    if let s = e?.string, s == "none" || effort[s] != nil { return s }
    return JS.truthy(S) && JS.truthy(S["showRir"]) ? "rir" : "none"
  }

  /// The config of a freshly added exercise.
  public static func defaultConfig(_ id: JSON?, _ mode: JSON?, _ S: JSON?) -> Obj {
    let m = JS.truthy(mode) ? (mode?.string ?? JS.string(mode)) : modeOf(.object(id.map { ["id": $0] } ?? [:]))
    if m == "cardio" { return ["sets": .number(1), "min": .number(20), "speed": .number(8)] }
    var o: Obj = m == "time"
      ? ["sets": .number(3), "sec": .number(45), "weight": .number(0), "mode": .string("time")]
      : ["sets": .number(3), "reps": .number(10), "weight": .number(0), "mode": .string("reps")]
    if Exercises.isBodyweightEq(id) { o["bodyweight"] = .bool(true) }
    if JS.truthy(S["sideEx"][JS.string(id)]["on"]) { o["side"] = .bool(true) }
    return o
  }

  // MARK: supersets

  static let sgNameMax = 40
  /// Drop superset ids that no longer have an adjacent partner, then let names and rests follow the groups.
  public static func cleanupSg(_ ex: [JSON]) -> [JSON] {
    var ex = ex
    for i in ex.indices {
      let sg = ex[i]["sg"]
      guard JS.truthy(sg) else { continue }
      let before = i > 0 ? ex[i - 1]["sg"] : nil, after = i + 1 < ex.count ? ex[i + 1]["sg"] : nil
      if !(before == sg || after == sg) { ex[i] = without(ex[i], "sg") }
    }
    return syncSupersetMeta(ex)
  }
  static func without(_ v: JSON, _ keys: String...) -> JSON {
    guard case .object(var o) = v else { return v }
    for k in keys { o[k] = nil }
    return .object(o)
  }

  public static func syncSupersetMeta(_ ex: [JSON]) -> [JSON] {
    var ex = ex
    var order: [JSON] = []
    var groups: [JSON: (name: JSON?, rest: Double)] = [:]
    for i in ex.indices {
      let e = ex[i]
      guard JS.truthy(e["sg"]) else { if JS.truthy(e) { ex[i] = without(e, "sgName", "sgRest") }; continue }
      let sg = e["sg"]!
      if groups[sg] == nil { order.append(sg); groups[sg] = (nil, 0) }
      if !JS.truthy(groups[sg]!.name), JS.truthy(e["sgName"]) { groups[sg]!.name = e["sgName"] }
      if groups[sg]!.rest == 0, JS.number(e["sgRest"]) > 0 { groups[sg]!.rest = JS.number(e["sgRest"]) }
    }
    for sg in order {
      let g = groups[sg]!
      let clean = String(utf16Prefix((JS.truthy(g.name) ? JS.string(g.name) : "").trimmingCharacters(in: .whitespacesAndNewlines), sgNameMax))
      let sec = g.rest > 0 ? JS.round(g.rest) : 0
      for i in ex.indices where JS.truthy(ex[i]) && ex[i]["sg"] == sg {
        guard case .object(var o) = ex[i] else { continue }
        o["sgName"] = clean.isEmpty ? nil : .string(clean)
        o["sgRest"] = sec != 0 ? .num(sec) : nil
        ex[i] = .object(o)
      }
    }
    return ex
  }
  static func utf16Prefix(_ s: String, _ n: Int) -> String {
    let u = Array(s.utf16)
    return u.count <= n ? s : String(decoding: u.prefix(n), as: UTF16.self)
  }

  static func contiguousSgGroup(_ items: [JSON], _ idx: Int) -> [Int] {
    let sg = idx >= 0 && idx < items.count ? items[idx]["sg"] : nil
    guard JS.truthy(sg) else { return [idx] }
    var first = idx, last = idx
    while first > 0 && items[first - 1]["sg"] == sg { first -= 1 }
    while last + 1 < items.count && items[last + 1]["sg"] == sg { last += 1 }
    return Array(first...last)
  }

  static func freshSg(_ items: [JSON], _ first: Int, _ second: Int) -> String {
    let base = "sg-\(min(first, second))-\(max(first, second))"
    var sg = base, n = 2
    while items.contains(where: { $0["sg"] == .string(sg) }) { sg = "\(base)-\(n)"; n += 1 }
    return sg
  }

  /// Pair two adjacent entries into one superset (nil where the web throws: not adjacent, out of range).
  public static func pairAdjacent(_ items: [JSON], _ first: Int, _ second: Int, _ groupId: JSON? = nil) -> [JSON]? {
    guard first >= 0, second >= 0, first < items.count, second < items.count, JS.truthy(items[first]), JS.truthy(items[second]),
          abs(first - second) == 1 else { return nil }
    var next = items.map { JSON.object(JS.objectOf($0)) }
    let left = min(first, second), right = max(first, second)
    let group: JSON = JS.truthy(groupId) ? groupId! : JS.truthy(next[left]["sg"]) ? next[left]["sg"]! : JS.truthy(next[right]["sg"]) ? next[right]["sg"]! : .string(freshSg(next, left, right))
    for i in Set(contiguousSgGroup(next, left) + contiguousSgGroup(next, right)) {
      var o = JS.objectOf(next[i]); o["sg"] = group; next[i] = .object(o)
    }
    return next
  }

  public static func unpairSuperset(_ items: [JSON], _ idx: Int) -> [JSON]? {
    guard idx >= 0, idx < items.count, JS.truthy(items[idx]) else { return nil }
    var next = items.map { JSON.object(JS.objectOf($0)) }
    next[idx] = without(next[idx], "sg")
    for i in next.indices where JS.truthy(next[i]["sg"]) {
      let sg = next[i]["sg"]
      let before = i > 0 ? next[i - 1]["sg"] : nil, after = i + 1 < next.count ? next[i + 1]["sg"] : nil
      if !(before == sg || after == sg) { next[i] = without(next[i], "sg") }
    }
    return next
  }

  /// Consecutive items sharing a superset id, as units of indices.
  public static func supersetUnits(_ items: [JSON]) -> [[Int]] {
    var units: [[Int]] = []
    for (i, e) in items.enumerated() {
      let prev = i > 0 ? items[i - 1] : nil
      if i > 0, JS.truthy(e["sg"]), JS.truthy(prev), JS.truthy(prev["sg"]), e["sg"] == prev["sg"] { units[units.count - 1].append(i) }
      else { units.append([i]) }
    }
    return units
  }

  /// A saved session's entries in sections: one per routine, inside each its superset units.
  public static func sessionSections(_ entries: JSON?) -> [Obj] {
    let list = entries?.array ?? []
    var sections: [(rid: JSON, items: [Int])] = []
    for (i, e) in list.enumerated() {
      let rid: JSON = JS.truthy(e["rid"]) ? e["rid"]! : .null
      if let k = sections.firstIndex(where: { $0.rid == rid }) { sections[k].items.append(i) } else { sections.append((rid, [i])) }
    }
    return sections.map { s in
      ["rid": s.rid, "items": .array(s.items.map { .number(Double($0)) }),
       "units": .array(supersetUnits(s.items.map { list[$0] }).map { u in .array(u.map { .number(Double(s.items[$0])) }) })]
    }
  }

  public static func moveSupersetUnit(_ items: [JSON], _ index: Int, _ direction: Int) -> [JSON]? {
    guard direction == -1 || direction == 1 else { return nil }
    var units = supersetUnits(items)
    guard let source = units.firstIndex(where: { $0.contains(index) }) else { return nil }
    let target = source + direction
    guard target >= 0, target < units.count else { return nil }
    units.swapAt(source, target)
    return units.flatMap { $0 }.map { items[$0] }
  }

  /// The routine editor's up/down arrows: inside a superset a member moves past the next; at its edge it leaves it.
  public static func moveRoutineEntry(_ items: [JSON], _ index: Int, _ direction: Int) -> [JSON]? {
    guard direction == -1 || direction == 1, index >= 0, index < items.count else { return nil }
    let group = contiguousSgGroup(items, index)
    if group.count < 2 { return moveSupersetUnit(items, index, direction) }
    var next = items
    let other = index + direction
    if group.contains(other) { next.swapAt(index, other); return next }
    next[index] = without(items[index], "sg")
    let rest = group.filter { $0 != index }
    if rest.count == 1 { next[rest[0]] = without(items[rest[0]], "sg") }
    return next
  }

  // MARK: "last time"

  /// Is this saved entry left out of progression and read-back?
  public static func entryExcluded(_ w: JSON?, _ entry: JSON?) -> Bool {
    w["excludeFromProgression"] == .bool(true) || entry["noProg"] == .bool(true)
  }

  /// Which routine a saved entry was planned by.
  public static func entryRoutineId(_ w: JSON?, _ en: JSON?) -> JSON {
    if JS.truthy(en["rid"]) { return en["rid"]! }
    if JS.arrayOf(w["entries"]).contains(where: { JS.truthy($0) && JS.truthy($0["rid"]) }) { return .null }
    let ids = w["routineIds"]
    let first: JSON? = JS.isNullish(ids) ? nil : (ids!.array.map { $0.first } ?? ids)
    if let f = first, f != .null { return f }
    return JS.isNullish(w["routineId"]) ? .null : w["routineId"]!
  }

  static func entryIn(_ w: JSON, _ exId: JSON?, _ rid: JSON?) -> JSON? {
    JS.arrayOf(w["entries"]).first { e in JS.truthy(e) && e["id"] == exId && (!JS.truthy(rid) || entryRoutineId(w, e) == rid) }
  }

  /// The last counting session of an exercise: `{ d, sets, target, rid?, planned? }`, or nil. A routine's own first.
  public static func lastEntryFor(_ S: JSON?, _ exId: JSON?, _ rid: JSON? = nil) -> Obj? {
    if JS.truthy(rid), let own = lastEntryIn(S, exId, rid) { return own }
    return lastEntryIn(S, exId, nil)
  }

  static func lastEntryIn(_ S: JSON?, _ exId: JSON?, _ rid: JSON?) -> Obj? {
    for w in JS.arrayOf(S["workouts"]).reversed() {
      guard let en = entryIn(w, exId, rid), !entryExcluded(w, en) else { continue }
      let done = JS.arrayOf(en["sets"]).filter { JS.truthy($0["done"]) && !WorkoutModel.isWarmupRow($0) }
      guard !done.isEmpty else { continue }
      var o: Obj = ["sets": .array(done), "target": JS.truthy(en["target"]) ? en["target"]! : .null]
      o["d"] = w["d"]
      let slot = entryRoutineId(w, en)
      if JS.truthy(slot) { o["rid"] = slot }
      if JS.truthy(en["planned"]) { o["planned"] = en["planned"] }
      return o
    }
    return nil
  }

  /// The workout's Previous column, one label per row of today's `entry` (nil: nothing to show, a "—").
  /// The reference is the most recent earlier workout, by time not array order, holding completed working sets of
  /// this exercise logged the same way, in any routine (unlike `lastEntryFor`, which prefers the routine for
  /// progression and drops warm-ups). For a session in the past (`editingWorkoutId` / `backfill.replaceId`, or simply
  /// an earlier `start`), that workout and everything at or after its start are out. The k-th warm-up pairs with that
  /// session's k-th warm-up and the k-th working set with its k-th working set; a set not done then stays a gap.
  /// Only today's row kinds are read, never its numbers, so typing, ticking or adding a set leaves it as it was.
  public static func previousLabels(_ S: JSON?, _ entry: JSON, active: JSON?, locale: Locale = Labels.posix) -> [String?] {
    let unit = S["unit"]?.string ?? "kg"
    return previousRows(S, entry, active: active).map { m in
      m.map { previousText($0.row, $0.target, unit: unit, speedUnit: Labels.speedUnitOf(S), locale: locale) + ($0.warm ? " (W)" : "") }
    }
  }

  /// Previous for a per-side set, one line per side: what that side did last time ("20 kg × 8", "0 kg × 8"), nil where
  /// it has none (not done, or no earlier set). Last time not split by side: its whole line on L, nothing on R.
  public static func previousSideLabels(_ S: JSON?, _ entry: JSON, active: JSON?, locale: Locale = Labels.posix) -> [(l: String?, r: String?)] {
    let unit = S["unit"]?.string ?? "kg"
    return previousRows(S, entry, active: active).map { m in
      guard let m else { return (nil, nil) }
      let w = m.warm ? " (W)" : ""
      guard WorkoutModel.isSideSet(m.row) else { return (previousText(m.row, m.target, unit: unit, speedUnit: Labels.speedUnitOf(S), locale: locale) + w, nil) }
      let one = { (k: String) -> String? in
        m.row["sides"][k]["done"] == .bool(true) ? sideText(m.row["sides"][k], m.target, unit: unit, locale: locale) + w : nil
      }
      return (one("L"), one("R"))
    }
  }

  /// Last time's same set for each of today's rows (warm-ups matched to warm-ups), with that entry's settings.
  static func previousRows(_ S: JSON?, _ entry: JSON, active: JSON?) -> [(row: JSON, target: JSON, warm: Bool)?] {
    let exId = entry["id"]
    let mode = modeOf(entryCfg(entry))
    let cutoff = workoutAt(active)
    let skip = [active["editingWorkoutId"], active["backfill"]["replaceId"]].compactMap { $0 }.filter(JS.truthy)
    var best: (at: Double, warm: [JSON], work: [JSON], target: JSON)?
    for w in JS.arrayOf(S["workouts"]) {
      let at = workoutAt(w)
      guard at.isFinite, !(cutoff.isFinite && at >= cutoff), !skip.contains(where: { $0 == w["id"] }) else { continue }
      if let b = best, at < b.at { continue }
      let es = JS.arrayOf(w["entries"]).filter { $0["id"] == exId && modeOf(entryCfg($0)) == mode }
      let rows = es.flatMap { JS.arrayOf($0["sets"]) }
      let work = rows.filter { !WorkoutModel.isWarmupRow($0) }
      guard work.contains(where: WorkoutModel.hasCompletedWork) else { continue }
      best = (at, rows.filter(WorkoutModel.isWarmupRow), work, entryCfg(es[0]))
    }
    let today = JS.arrayOf(entry["sets"])
    return today.indices.map { i in
      guard let b = best else { return nil }
      let warm = WorkoutModel.isWarmupRow(today[i])
      let k = today.prefix(i).filter { WorkoutModel.isWarmupRow($0) == warm }.count
      let pool = warm ? b.warm : b.work
      guard k < pool.count, WorkoutModel.hasCompletedWork(pool[k]) else { return nil }
      return (pool[k], b.target, warm)
    }
  }

  /// One side's (or one set's) load × reps as Previous writes it: "62.5 kg × 6", "BW × 12", "+10 kg × 12".
  static func sideText(_ s: JSON?, _ cfg: JSON, unit: String, locale: Locale) -> String {
    let n = { (v: JSON?) in Labels.local(JS.number(v), locale) }
    let meaning = Dumbbells.dbLoadOf(cfg["dbLoad"]).flatMap { ["each", "total"].contains($0) ? " \($0)" : nil } ?? ""
    if isBw(cfg) { return JS.gt(s["w"], 0) ? "+\(n(s["w"])) \(unit) × \(n(s["r"]))" : "BW × \(n(s["r"]))" }
    // A limb's drops after it, as the web writes a drop set (Labels.setLabel): "30 kg × 8 ↘ 25×8".
    let drops = WorkoutModel.dropsOf(s).filter { JS.or0(Optional($0)["r"]) > 0 }.map { " ↘ \(n($0["w"]))×\(n($0["r"]))" }.joined()
    return "\(n(s["w"])) \(unit)\(Exercises.isAssisted(cfg) ? " assist" : meaning) × \(n(s["r"]))" + drops
  }

  /// One logged set as the Previous column writes it: "62.5 kg × 6", "BW × 12", "+10 kg × 12", "20 kg each × 8",
  /// "L 10 kg × 8 · R —". Drop sets, rest-pause, timed and cardio sets keep the web's own line (Labels.setLabel).
  /// `effort`: a saved workout's detail, which also says "F" for a set to failure and the RIR/RPE logged (per side).
  public static func previousText(_ row: JSON, _ cfg: JSON, unit: String, speedUnit: String, locale: Locale, effort: Bool = false) -> String {
    let n = { (v: JSON?) in Labels.local(JS.number(v), locale) }
    let plain = { (r: JSON) in WorkoutModel.dropsOf(r).isEmpty && WorkoutModel.clustersOf(r).isEmpty }
    guard modeOf(cfg) == "reps", plain(row), WorkoutModel.isSideSet(row) ? ["L", "R"].allSatisfy({ plain(row["sides"][$0] ?? .null) }) : true else {
      return Labels.setLabel(cfg["id"], row, cfg, speedUnit: speedUnit)
    }
    let one = { (s: JSON?) in sideText(s, cfg, unit: unit, locale: locale) }
    let tail = { (s: JSON?) -> String in
      guard effort, let k = ["rir", "rpe"].first(where: { !JS.isNullish(s[$0]) }) else { return "" }
      return " (\(k.uppercased()) \(n(s[k])))"
    }
    let fail = effort && WorkoutModel.isFailureSet(row) ? " F" : ""
    if WorkoutModel.isSideSet(row) {
      return ["L", "R"].map { k in "\(k) " + (row["sides"][k]["done"] == .bool(true) ? one(row["sides"][k]) + tail(row["sides"][k]) : "—") }
        .joined(separator: " · ") + fail
    }
    return one(row) + fail + tail(row)
  }

  /// An entry's settings with its exercise id, as the workout screen reads them.
  static func entryCfg(_ e: JSON) -> JSON { var c = JS.objectOf(e["target"]); c["id"] = e["id"]; return .object(c) }

  public static let noteMax = 500

  /// The newest pinned session note for this exercise: `{ note, d }`, or nil.
  public static func pinnedNoteFor(_ S: JSON?, _ exId: JSON?) -> Obj? {
    let editing = S["active"]["editingWorkoutId"]
    for w in JS.arrayOf(S["workouts"]).reversed() {
      if !JS.isNullish(editing) {
        let key: JSON = !JS.isNullish(w["id"]) ? w["id"]! : .string("\(JS.string(w["d"]))|\(JS.string(w["start"]))")
        if key == editing { continue }
      }
      let en = JS.arrayOf(w["entries"]).first { $0["id"] == exId }
      let note = (JS.truthy(en["note"]) ? JS.string(en["note"]) : "").trimmingCharacters(in: .whitespacesAndNewlines)
      if !note.isEmpty, JS.truthy(en["notePin"]) {
        var o: Obj = ["note": .string(note)]; o["d"] = w["d"]; return o
      }
    }
    return nil
  }

  /// The standing note for an exercise.
  public static func exNoteFor(_ S: JSON?, _ exId: JSON?) -> String? {
    let v = S["exNotes"][JS.string(exId)]
    let s = (JS.truthy(v) ? JS.string(v) : "").trimmingCharacters(in: .whitespacesAndNewlines)
    return s.isEmpty ? nil : s
  }

  /// A freestyle exercise starts from the last target actually trained.
  public static func freestyleConfig(_ S: JSON?, _ cfg: JSON?) -> Obj {
    guard let last = lastEntryFor(S, cfg["id"]) else { return JS.objectOf(cfg) }
    var o = JS.objectOf(cfg)
    var lastTarget = JS.objectOf(last["target"]); lastTarget["dbLoad"] = nil
    for (k, v) in lastTarget { o[k] = v }
    o["id"] = cfg["id"]
    o["sets"] = .num(Swift.max(1, Double(JS.arrayOf(last["sets"]).count)))
    return o
  }

  public static func bestWeightFor(_ S: JSON?, _ exId: JSON?, _ as: String? = nil) -> Double {
    let H = `as` != nil && !`as`!.isEmpty ? Dumbbells.historyAs(S, exId, `as`) : S
    var best = 0.0
    for w in JS.arrayOf(H["workouts"]) {
      for e in JS.arrayOf(w["entries"]) where e["id"] == exId {
        let entryBest = bestWeightForEntry(e)
        if entryBest > 0 { best = best > 0 ? Exercises.betterWeight(exId, best, entryBest) : entryBest }
      }
    }
    return best
  }

  // MARK: building a session's rows

  public static let maxPlannedWarmups = 5
  /// The most rows one exercise is read as (set counts, drops): the editor adds up to RoutineDraft.maxSets, but a
  /// document can say anything, and a count past what a phone can hold is read as this rather than trapped on.
  public static let maxRows = 100

  /// The rows a planned exercise starts with: its work sets, after however many warm-ups the routine asks for.
  /// `options`: rid, preferLast, useTarget, planReps, step (a number, or the owned dumbbells as an array).
  public static func buildSets(_ S: JSON?, _ cfg: JSON?, _ options: Obj = [:]) -> [JSON] {
    let rows = buildWorkSets(S, cfg, options)
    let warm = warmupCount(cfg)
    if warm == 0 { return rows }
    let mode = modeOf(cfg)
    var out = rows
    let floor = barFloor(S, cfg["id"])
    for _ in 0..<warm { out = insertWarmupRow(out, mode, cfg, step: options["step"], floor: .num(floor)) }
    return out
  }

  /// The warm-ups a planned exercise starts with: its rounded count, 0 for nonsense, at most maxPlannedWarmups (a
  /// stored 8 starts five; 1e100 too). Read without converting the stored number first, so nothing traps.
  public static func warmupCount(_ cfg: JSON?) -> Int {
    let r = JS.round(JS.number(cfg["warmupSets"]))
    return r.isNaN || r <= 0 ? 0 : Int(Swift.min(Double(maxPlannedWarmups), r))
  }

  /// The lightest warm-up a lift can have: its bar, 0 for anything without one.
  public static func barFloor(_ S: JSON?, _ exId: JSON?) -> Double {
    let b = Exercises.barWeightFor(S, exId)
    return JS.truthy(b) ? JS.number(b) : 0
  }

  /// The working sets an exercise starts with, as Home, the editor and the workout all count them: its count (2.5 is
  /// 3, as the web's loop runs), one when it has none or nonsense, and at most what maxRows holds: a timed per-side set
  /// is a left row and a right row, so 50 of those. The stored count is never changed by reading it.
  public static func setCount(_ cfg: JSON?) -> Int {
    let n = JS.number(cfg["sets"])
    let cap = modeOf(cfg) == "time" && isPerSide(cfg) ? maxRows / 2 : maxRows
    return n.isNaN || n < 1 ? 1 : JS.int(n.rounded(.up), 1, cap)
  }

  /// Whether the saved count is more than a workout can hold (setCount is less than it): the editor says so, and
  /// leaves the saved number alone.
  public static func storedBeyondRows(_ cfg: JSON?) -> Bool {
    let n = JS.number(cfg["sets"])
    return !n.isNaN && n.rounded(.up) > Double(setCount(cfg))
  }

  /// A workout's length in whole minutes (0 without a start and a later end).
  public static func durationMins(_ w: JSON?) -> Int {
    let start = JS.number(w["start"]), end = JS.number(w["end"])
    return end > start ? JS.int(((end - start) / 60000).rounded(), 0, 1_000_000_000) : 0
  }

  /// `n` as a JS loop bound `for (i = 0; i < n; i++)`, at most maxRows.
  static func loopCount(_ n: Double) -> Int { n.isNaN || n <= 0 ? 0 : JS.int(n.rounded(.up), 0, maxRows) }

  static func buildWorkSets(_ S: JSON?, _ cfg: JSON?, _ options: Obj) -> [JSON] {
    let preferLast = JS.truthy(options["preferLast"]), useTarget = JS.truthy(options["useTarget"])
    let last = lastEntryFor(S, cfg["id"], options["rid"])
    let lastSets = JS.arrayOf(last?["sets"])
    let n = setCount(cfg)
    let mode = modeOf(cfg)
    var sets: [JSON] = []
    let at = { (i: Int) -> JSON? in i < lastSets.count ? lastSets[i] : lastSets.last }
    let prevAt = { (i: Int) -> JSON? in !useTarget && last != nil ? at(i) : nil }
    let planReps = JS.truthy(options["planReps"]) && !preferLast && JS.gt(cfg["reps"], 0)

    if mode == "cardio" {
      for i in 0..<n {
        let prev = prevAt(i)
        var row: Obj = ["done": .bool(false)]
        row["min"] = prev != nil ? prev["min"] : (JS.truthy(cfg["min"]) ? cfg["min"] : .number(20))
        row["speed"] = prev != nil ? prev["speed"] : (JS.truthy(cfg["speed"]) ? cfg["speed"] : .number(8))
        for (k, v) in inclineFrom(prev) { row[k] = v }
        sets.append(.object(row))
      }
      return sets
    }
    if mode == "time" {
      // A per-side set is two rows, L then R: whole pairs only.
      for i in 0..<(isPerSide(cfg) ? n * 2 : n) {
        let prev = prevAt(i)
        let carried = prev != nil && JS.gt(prev["sec"], 0) ? prev : nil
        var row: Obj = ["done": .bool(false)]
        row["sec"] = carried != nil ? carried["sec"] : (JS.truthy(cfg["sec"]) ? cfg["sec"] : .number(45))
        row["w"] = carried != nil ? (JS.truthy(carried["w"]) ? carried["w"] : .number(0)) : (JS.truthy(cfg["weight"]) ? cfg["weight"] : .number(0))
        if isPerSide(cfg) { row["side"] = .string(i % 2 == 0 ? "L" : "R") }
        sets.append(.object(row))
      }
      return sets
    }
    let conf = S["exWeights"][JS.string(cfg["id"])]
    for i in 0..<n {
      let prev = prevAt(i)
      let usable = prev != nil && JS.gt(prev["r"], 0) ? prev : nil
      let lastRegular = last != nil ? at(i) : nil
      let w: JSON? = useTarget
        ? (JS.gt(cfg["weight"], 0) ? cfg["weight"] : (lastRegular != nil && JS.gt(lastRegular["r"], 0) ? lastRegular["w"] : cfg["weight"]))
        : usable != nil ? usable["w"] : (JS.truthy(conf) && JS.gt(conf["w"], 0) ? conf["w"] : cfg["weight"])
      var row: Obj = ["done": .bool(false)]
      row["w"] = w
      row["r"] = planReps || usable == nil ? cfg["reps"] : usable["r"]
      if Pyramid.isPyramid(cfg) {
        let target = Pyramid.pyramidTargetAt(JS.arrayOf(cfg["pyramid"]), i)
        let seed = usable ?? (lastRegular != nil && JS.gt(lastRegular["r"], 0) ? lastRegular : nil)
        if target == .string(Pyramid.max) { row["r"] = seed != nil ? seed["r"] : .number(0); row["max"] = .bool(true) }
        else { row["r"] = target }
        let planned = Pyramid.pyramidWeightAt(cfg, i)
        if planned > 0 && !(preferLast && usable != nil) { row["w"] = .num(planned) }
        else if useTarget, seed != nil { row["w"] = seed["w"] }
      }
      if isPerSide(cfg) {
        sets.append(.object(usable != nil && WorkoutModel.isSideSet(usable) ? seedSideFromLast(.object(row), usable, planReps) : WorkoutModel.makeSideSet(.object(row))))
      } else {
        sets.append(.object(row))
      }
    }
    return sets
  }

  static func seedSideFromLast(_ row: JSON, _ prev: JSON?, _ planReps: Bool) -> Obj {
    var base = WorkoutModel.makeSideSet(row)
    guard WorkoutModel.isSideSet(prev) else { return base }
    let baseSides = base["sides"]
    let carry = { (s: JSON?, key: String) -> JSON in
      .object(["w": .num(JS.or0(s["w"])), "r": planReps ? (baseSides[key]["r"] ?? .null) : .num(JS.or0(s["r"])), "done": .bool(false)])
    }
    base["sides"] = .object(["L": carry(prev["sides"]["L"], "L"), "R": carry(prev["sides"]["R"], "R")])
    return WorkoutModel.syncSideAggregate(.object(base))
  }

  /// Stamps every work row with the planned intensifier (after the prescription), then "last set to failure".
  public static func applyIntensifierPlan(_ sets: [JSON], _ cfg: JSON?, grid: JSON? = nil, gridFn: ((Double) -> Double)? = nil) -> [JSON] {
    applyFailurePlan(shapeRows(sets, cfg, grid: grid, gridFn: gridFn), cfg)
  }

  public static func applyFailurePlan(_ sets: [JSON], _ cfg: JSON?) -> [JSON] {
    guard JS.truthy(cfg), cfg["lastToFailure"] == .bool(true), modeOf(cfg) != "cardio" else { return sets }
    guard let last = sets.lastIndex(where: { !WorkoutModel.isWarmupRow($0) }) else { return sets }
    let from = last > 0 && sets[last]["side"] == .string("R") && sets[last - 1]["side"] == .string("L") ? last - 1 : last
    return sets.enumerated().map { i, s in
      guard i >= from, i <= last, !JS.truthy(s["done"]) else { return s }
      var o = JS.objectOf(s); o["failure"] = .bool(true); return .object(o)
    }
  }

  static func shapeRows(_ sets: [JSON], _ cfg: JSON?, grid: JSON?, gridFn: ((Double) -> Double)?) -> [JSON] {
    let kind = JS.truthy(cfg) && JS.truthy(cfg["intensifier"]) ? cfg["intensifier"]["type"] : nil
    if kind == .string("dropset") {
      let c = JS.round(JS.number(cfg["intensifier"]["count"]))
      let count = Swift.max(1, c.isNaN || c == 0 ? 1 : c)
      let pct = cfg["intensifier"]["pct"]
      let withDrops = { (row: JSON?) -> JSON in
        var drops: [JSON] = []
        var w: JSON? = JS.truthy(row["w"]) ? row["w"] : .number(0)
        for _ in 0..<loopCount(count) {
          let next = WorkoutModel.nextDropWeight(w, pct, grid: grid, gridFn: gridFn)
          w = .num(next)
          var d: Obj = ["w": .num(next)]; d["r"] = row["r"]
          drops.append(.object(d))
        }
        var o = JS.objectOf(row); o["type"] = .string("dropset"); o["drops"] = .array(drops)
        return .object(o)
      }
      return sets.map { s in
        if WorkoutModel.isWarmupRow(s) { return s }
        if WorkoutModel.isSideSet(s) {
          var o = JS.objectOf(s)
          o["sides"] = .object(["L": withDrops(s["sides"]["L"]), "R": withDrops(s["sides"]["R"])])
          return .object(WorkoutModel.syncSideAggregate(.object(o)))
        }
        return withDrops(s)
      }
    }
    guard kind == .string("restpause") else { return sets }
    let ints = cfg["intensifier"]
    let restSec = JS.max(5, JS.truthy(ints["restSec"]) ? JS.number(ints["restSec"]) : 15)
    let tr = JS.round(JS.number(ints["totalReps"]))
    let totalReps = Swift.max(1, tr.isNaN || tr == 0 ? 1 : tr)
    let firstWork = sets.first { !WorkoutModel.isWarmupRow($0) } ?? sets.first
    let w: JSON = JS.truthy(firstWork["w"]) ? firstWork["w"]! : .number(0)
    let rr = JS.round(JS.number(cfg["reps"]))
    let warmup: Obj = ["w": w, "r": .num(Swift.max(1, rr.isNaN || rr == 0 ? 1 : rr)), "done": .bool(false), "phase": .string("warmup")]
    let clusters = { (reps: Double) -> JSON in .array(WorkoutModel.splitBurstReps(.num(reps)).map { .object(["r": .num($0), "restSec": .num(restSec)]) }) }
    var work: Obj = ["w": w, "r": .num(totalReps), "done": .bool(false), "type": .string("restpause"), "clusters": clusters(totalReps)]
    if isPerSide(cfg) {
      let source = sets.first { !WorkoutModel.isWarmupRow($0) }
      let side = { (key: String, reps: Double) -> JSON in
        let sw = source["sides"][key]["w"]
        return .object(["w": JS.isNullish(sw) ? w : sw!, "r": .num(reps), "done": .bool(false), "type": .string("restpause"), "clusters": clusters(reps)])
      }
      work["sides"] = .object(["L": side("L", (totalReps / 2).rounded(.up)), "R": side("R", (totalReps / 2).rounded(.down))])
      return [.object(WorkoutModel.makeSideSet(.object(warmup))), .object(WorkoutModel.syncSideAggregate(.object(work)))]
    }
    return [.object(warmup), .object(work)]
  }

  // MARK: incline (lib/incline.js)

  public static func hasIncline(_ s: JSON?) -> Bool { JS.number(s["incline"]) > 0 }
  public static func inclineFrom(_ s: JSON?) -> Obj { hasIncline(s) ? ["incline": .num(JS.number(s["incline"]))] : [:] }

  // MARK: volume, days, counts

  public static func workoutVolume(_ w: JSON?) -> Double {
    var v = 0.0
    for e in JS.arrayOf(w["entries"]) {
      let f = Dumbbells.volumeFactor(e)
      for s in JS.arrayOf(e["sets"]) where !WorkoutModel.isWarmupRow(s) { v += WorkoutModel.completedVolumeOf(s) * f }
    }
    return v
  }

  static func timestampOf(_ v: JSON?) -> Double? {
    if case .number(let n)? = v { return n.isFinite ? n : nil }
    if case .string(let s)? = v, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      let n = JS.number(v); return n.isFinite ? n : nil
    }
    return nil
  }

  /// A finished session's local calendar day.
  public static func workoutDay(_ w: JSON?) -> String? {
    let day = JS.truthy(w["d"]) ? JS.string(w["d"]) : ""
    if isDay(day), let date = Dates.noon(day), Dates.isoOf(date) == day { return day }
    if let start = timestampOf(w["start"]), abs(start) <= 8.64e15 { return Dates.isoOf(Date(timeIntervalSince1970: start / 1000)) }
    return nil
  }

  public static func workoutDuration(_ w: JSON?) -> Double {
    guard let s = timestampOf(w["start"]), let e = timestampOf(w["end"]) else { return 0 }
    return Swift.max(0, e - s)
  }

  public static func setUnits(_ s: JSON?) -> Double { WorkoutModel.isSideSet(s) ? 2 : 1 }
  public static func doneUnits(_ s: JSON?) -> Double {
    if WorkoutModel.isSideSet(s) { return (JS.truthy(s["sides"]["L"]["done"]) ? 1 : 0) + (JS.truthy(s["sides"]["R"]["done"]) ? 1 : 0) }
    return JS.truthy(s["done"]) ? 1 : 0
  }
  public static func setUnitsTotal(_ entries: JSON?) -> Double {
    JS.arrayOf(entries).reduce(0) { n, e in n + JS.arrayOf(e["sets"]).reduce(0) { $0 + setUnits($1) } }
  }
  /// What a saved set left open says in History: nil when its work was done; "Not done"; or, on a per-side set with
  /// one limb done, which limb was not ("R not done").
  public static func openMark(_ s: JSON?) -> String? {
    if WorkoutModel.isSideSet(s) {
      let open = ["L", "R"].filter { s["sides"][$0]["done"] != .bool(true) }
      return open.isEmpty ? nil : open.count == 2 ? "Not done" : "\(open[0]) not done"
    }
    return s["done"] == .bool(true) ? nil : "Not done"
  }

  public static func setsDone(_ w: JSON?) -> Double {
    JS.arrayOf(w["entries"]).reduce(0) { n, e in n + JS.arrayOf(e["sets"]).reduce(0) { $0 + doneUnits($1) } }
  }
  public static func workSetsDone(_ w: JSON?) -> Double {
    JS.arrayOf(w["entries"]).reduce(0) { n, e in n + JS.arrayOf(e["sets"]).reduce(0) { $0 + (WorkoutModel.isWarmupRow($1) ? 0 : doneUnits($1)) } }
  }
  public static func lastBW(_ S: JSON?) -> JSON? { JS.arrayOf(S["bodyweight"]).last }

  // MARK: the workout screen's row edits

  /// An explicit work-set weight edit cascades onto the later inherited, open work sets.
  public static func cascadeWeight(_ rows: [JSON], _ from: Int, _ value: JSON?, side: String? = nil, backoffStep: JSON? = nil) -> [JSON] {
    guard from >= 0, from < rows.count, JS.truthy(rows[from]), !WorkoutModel.isWarmupRow(rows[from]) else { return rows }
    let source = rows[from]
    let sides: [String]? = WorkoutModel.isSideSet(source) ? (side.map { [$0] } ?? ["L", "R"]) : nil
    var next = rows
    let stepDown = JS.gt(backoffStep ?? .number(0), 0) && !JS.isNullish(value)
    var k = 0.0
    let setWeight = { (row: JSON?) -> Obj in
      var out = JS.objectOf(row)
      if JS.isNullish(value) { out["w"] = nil }
      else { out["w"] = stepDown ? .num(Backoff.backoffAt(value, k, backoffStep)) : value }
      return out
    }
    for j in (from + 1)..<Swift.max(from + 1, next.count) {
      let row = next[j]
      if WorkoutModel.isWarmupRow(row) { continue }
      k += 1
      if let sides {
        guard WorkoutModel.isSideSet(row) else { continue }
        var out = row
        for key in sides {
          let current = out["sides"][key]
          if !JS.truthy(current) || current["done"] == .bool(true) || current["weightOrigin"] == .string(WorkoutModel.weightOriginManual) { continue }
          var o = JS.objectOf(out)
          var ss = JS.objectOf(out["sides"]); ss[key] = .object(setWeight(current)); o["sides"] = .object(ss)
          out = .object(WorkoutModel.syncSideAggregate(.object(o)))
        }
        next[j] = out
      } else if !WorkoutModel.isSideSet(row), !JS.truthy(row["done"]), row["weightOrigin"] != .string(WorkoutModel.weightOriginManual) {
        next[j] = .object(setWeight(row))
      }
    }
    return next
  }

  /// A warm-up rung rounded down to something loadable: the step's grid, or the heaviest owned bell under it.
  static func rungDown(_ x: Double, _ step: JSON?) -> Double {
    if let owned = step?.array { return Dumbbells.ownedFloor(owned.map(JS.number), x) }
    return (x / JS.number(step ?? .number(2.5))).rounded(.down) * JS.number(step ?? .number(2.5))
  }

  /// The warm-up block recomputed to ramp toward the weight the work rows actually carry.
  public static func rerampWarmups(_ rows: [JSON], step: JSON? = nil, floor: JSON? = nil) -> [JSON] {
    guard let firstWork = rows.firstIndex(where: { !WorkoutModel.isWarmupRow($0) }), firstWork > 0 else { return rows }
    let target = JS.truthy(rows[firstWork]["w"]) ? JS.number(rows[firstWork]["w"]) : 0
    guard target > 0 else { return rows }
    let fl = JS.number(floor ?? .number(0))
    var out = rows
    var from = 0.0
    for i in 0..<firstWork {
      if JS.truthy(out[i]["done"]) { from = JS.truthy(out[i]["w"]) ? JS.number(out[i]["w"]) : 0; continue }
      let w = target > from ? JS.min(target, JS.max(0, fl, rungDown(from + (target - from) / 2, step))) : target
      if WorkoutModel.isSideSet(out[i]) {
        var o = JS.objectOf(out[i])
        var L = JS.objectOf(out[i]["sides"]["L"]); L["w"] = .num(w)
        var R = JS.objectOf(out[i]["sides"]["R"]); R["w"] = .num(w)
        o["sides"] = .object(["L": .object(L), "R": .object(R)])
        out[i] = .object(WorkoutModel.syncSideAggregate(.object(o)))
      } else {
        var o = JS.objectOf(out[i]); o["w"] = .num(w); out[i] = .object(o)
      }
      from = w
    }
    return out
  }

  /// A warm-up row at the end of the warm-ups, halving what is left to the first work set.
  public static func insertWarmupRow(_ rows: [JSON], _ mode: String, _ target: JSON?, step: JSON? = nil, floor: JSON? = nil) -> [JSON] {
    let firstWork = rows.firstIndex { !WorkoutModel.isWarmupRow($0) }
    let at = firstWork ?? rows.count
    let prev: JSON? = at > 0 ? rows[at - 1] : nil
    let work: JSON? = firstWork.map { rows[$0] }
    let fl = JS.number(floor ?? .number(0))
    let rampTo = { (to: Double) -> Double in
      let from = prev != nil ? (JS.truthy(prev["w"]) ? JS.number(prev["w"]) : 0) : 0
      if !(to > 0) { return 0 }
      if to <= from { return to }
      return JS.min(to, JS.max(0, fl, rungDown(from + (to - from) / 2, step)))
    }
    let or = { (v: JSON?, d: Double) -> JSON? in JS.truthy(v) ? v : .number(d) }
    var warm: Obj = ["done": .bool(false), "phase": .string("warmup"), "warmup": .bool(true)]
    if mode == "cardio" {
      warm["min"] = prev != nil ? prev["min"] : work != nil ? work["min"] : or(target["min"], 20)
      warm["speed"] = prev != nil ? prev["speed"] : work != nil ? work["speed"] : or(target["speed"], 8)
      for (k, v) in inclineFrom(prev ?? work) { warm[k] = v }
    } else if mode == "time" {
      warm["sec"] = prev != nil ? prev["sec"] : work != nil ? work["sec"] : or(target["sec"], 45)
      warm["w"] = .num(rampTo(work != nil ? JS.number(or(work["w"], 0)) : JS.number(or(target["weight"], 0))))
    } else {
      warm["w"] = .num(rampTo(work != nil ? JS.number(or(work["w"], 0)) : JS.number(or(target["weight"], 0))))
      warm["r"] = work != nil ? work["r"] : prev != nil ? prev["r"] : target["reps"]
    }
    let row: JSON = mode == "reps" && isPerSide(target) ? .object(WorkoutModel.makeSideSet(.object(warm))) : .object(warm)
    var next = rows
    next.insert(row, at: at)
    return next
  }

  public static func canBeWarmup(_ row: JSON?) -> Bool {
    JS.truthy(row) && !WorkoutModel.isWarmupRow(row) && !WorkoutModel.isDropSet(row) && !WorkoutModel.isRestPauseSet(row)
  }

  /// "Make it a warm-up set": the row as a warm-up, moved to the end of the warm-ups.
  public static func makeWarmupAt(_ rows: [JSON], _ i: Int) -> [JSON] {
    guard i >= 0, i < rows.count, canBeWarmup(rows[i]) else { return rows }
    let src = rows[i]
    let wv: JSON = JS.truthy(src["w"]) ? src["w"]! : .number(0)
    var warm: Obj = ["w": wv, "done": .bool(JS.truthy(src["done"])), "phase": .string("warmup"), "warmup": .bool(true)]
    warm["r"] = src["r"]
    if WorkoutModel.isSideSet(src) {
      let plain = { (sd: JSON?) -> JSON in .object(JS.objectOf(sd).filter { $0.key != "rir" && $0.key != "rpe" }) }
      warm["sides"] = .object(["L": plain(src["sides"]["L"]), "R": plain(src["sides"]["R"])])
      warm = WorkoutModel.syncSideAggregate(.object(warm))
    }
    if !JS.isNullish(src["at"]) { warm["at"] = src["at"] }
    return placeRow(rows, i, .object(warm))
  }

  /// What making `row` a warm-up throws away (warm-ups carry no effort): "RIR 0", "RPE 9", "failure", per side "L RIR 1".
  /// Empty: nothing is lost and no question is needed. Converting back does not bring it back.
  public static func effortLostAsWarmup(_ row: JSON) -> [String] {
    func num(_ v: JSON?) -> String? { v.flatMap { JS.isNullish($0) ? nil : Today.num(JS.number($0)) } }
    var out: [String] = []
    if let v = num(row["rir"]) { out.append("RIR \(v)") }
    if let v = num(row["rpe"]) { out.append("RPE \(v)") }
    if row["failure"] == .bool(true) { out.append("failure") }
    if WorkoutModel.isSideSet(row) {
      for side in ["L", "R"] {
        if let v = num(row["sides"][side]["rir"]) { out.append("\(side) RIR \(v)") }
        if let v = num(row["sides"][side]["rpe"]) { out.append("\(side) RPE \(v)") }
      }
    }
    return out
  }

  /// "Count it as a working set": the first work set.
  public static func makeWorkAt(_ rows: [JSON], _ i: Int) -> [JSON] {
    guard i >= 0, i < rows.count, JS.truthy(rows[i]), WorkoutModel.isWarmupRow(rows[i]) else { return rows }
    return placeRow(rows, i, without(rows[i], "phase", "warmup"))
  }

  static func placeRow(_ rows: [JSON], _ i: Int, _ row: JSON) -> [JSON] {
    var next = rows
    next.remove(at: i)
    let firstWork = next.firstIndex { !WorkoutModel.isWarmupRow($0) } ?? next.count
    next.insert(row, at: firstWork)
    return next
  }

  /// The rows one set takes up at `i`: a timed per-side hold is an L and an R row. (start, count)
  public static func setSpanAt(_ rows: [JSON], _ i: Int) -> (Int, Int) {
    let at = { (k: Int) -> JSON? in k >= 0 && k < rows.count ? rows[k] : nil }
    if at(i)["side"] == .string("L") && at(i + 1)["side"] == .string("R") { return (i, 2) }
    if at(i)["side"] == .string("R") && at(i - 1)["side"] == .string("L") { return (i - 1, 2) }
    return (i, 1)
  }

  static let notCopied = ["done", "at", "planSec", "weightOrigin", "type", "drops", "clusters"]
  static func bare(_ src: JSON?) -> Obj { JS.objectOf(src).filter { !notCopied.contains($0.key) } }
  static func copyOfRow(_ src: JSON) -> JSON {
    if WorkoutModel.isSideSet(src) {
      let side = { (sd: JSON?) -> JSON in var o = bare(sd); o["done"] = .bool(false); return .object(o) }
      var o = bare(src)
      o["sides"] = .object(["L": side(src["sides"]["L"]), "R": side(src["sides"]["R"])])
      o["done"] = .bool(false)
      return .object(WorkoutModel.syncSideAggregate(.object(o)))
    }
    var o = bare(src); o["done"] = .bool(false); return .object(o)
  }

  public static func copySpanAt(_ rows: [JSON], _ i: Int) -> (start: Int, end: Int) {
    let work = { (k: Int) -> JSON? in
      guard k >= 0, k < rows.count, JS.truthy(rows[k]), !WorkoutModel.isWarmupRow(rows[k]) else { return nil }
      return rows[k]["side"]
    }
    let start = work(i) == .string("R") && work(i - 1) == .string("L") ? i - 1 : i
    let end = work(start) == .string("L") && work(start + 1) == .string("R") ? start + 1 : start
    return (start, end)
  }

  /// "One more like this one": a copy of row `i` (or its L/R pair) right below it, unticked.
  public static func copyRowAt(_ rows: [JSON], _ i: Int) -> [JSON] {
    guard i >= 0, i < rows.count, JS.truthy(rows[i]) else { return rows }
    let (start, end) = copySpanAt(rows, i)
    var next = rows
    next.insert(contentsOf: rows[start...end].map(copyOfRow), at: end + 1)
    return next
  }

  /// Undo for a removed set: `row` back at index `i`.
  public static func insertRowAt(_ rows: [JSON], _ i: Int?, _ row: JSON) -> [JSON] {
    var next = rows
    let at = i.map { Swift.max(0, Swift.min($0, next.count)) } ?? next.count
    next.insert(row, at: at)
    return next
  }

  /// Remove the set at `i` (both halves of a per-side pair), never emptying the entry.
  public static func removeRowAt(_ rows: [JSON], _ i: Int) -> [JSON] {
    let (start, count) = setSpanAt(rows, i)
    guard rows.count > count, start >= 0, start < rows.count else { return rows }
    var next = rows
    next.removeSubrange(start..<Swift.min(next.count, start + count))
    return next
  }
  public static func removeLastSet(_ rows: [JSON]) -> [JSON] { rows.isEmpty ? rows : removeRowAt(rows, rows.count - 1) }

  // MARK: reading an entry back

  static let metricModes = ["reps", "time", "cardio"]

  static func workRowsForMode(_ entry: JSON?, _ mode: JSON?) -> [JSON] {
    let source = JS.objectOf(entry)
    let target: JSON = .object(JS.objectOf(JS.truthy(source["target"]) ? source["target"] : .object(source)))
    let expected = WorkoutModel.normalizeMode(mode ?? .string("reps"), fallback: .string("reps"))
    return JS.arrayOf(source["sets"]).filter { WorkoutModel.phaseForSet($0) == "work" && WorkoutModel.modeForSet($0, target) == expected }
  }
  static func completedRowsForMode(_ entry: JSON?, _ mode: String) -> [JSON] {
    workRowsForMode(entry, .string(mode)).filter { WorkoutModel.hasCompletedWork($0) && !WorkoutModel.isWarmupRow($0) }
  }

  public static func metricRowsForEntry(_ entry: JSON?, _ mode: JSON? = nil) -> [JSON] {
    let requested = JS.token(mode)
    let resolved = metricModes.contains(requested) ? requested : metricModeForEntry(entry)
    return resolved.map { completedRowsForMode(entry, $0) } ?? []
  }

  /// The authoritative metric for an entry; reps rows take precedence.
  public static func metricModeForEntry(_ entry: JSON?, fallback: JSON? = nil) -> String? {
    for m in metricModes where !completedRowsForMode(entry, m).isEmpty { return m }
    return WorkoutModel.modeForEntry(entry, fallback: fallback)
  }

  public static func entriesForExercise(_ workout: JSON?, _ exId: JSON?) -> [JSON] {
    if JS.isNullish(exId) || exId == .string("") { return [] }
    return JS.arrayOf(workout["entries"]).filter { $0["id"] == exId }
  }

  /// Total reps from one completed row, counting only completed limbs of a per-side row.
  public static func completedRepsOf(_ set: JSON?) -> Double {
    if WorkoutModel.isSideSet(set) {
      return [set["sides"]["L"], set["sides"]["R"]].filter { $0["done"] == .bool(true) }.reduce(0) { $0 + JS.max(0, JS.or0($1["r"])) }
    }
    return set["done"] == .bool(true) ? JS.max(0, JS.or0(set["r"])) : 0
  }

  /// Best load from completed work rows, with the guarded legacy topW fallback.
  public static func bestWeightForEntry(_ entry: JSON?) -> Double {
    let e: JSON = entry ?? .object([:])
    let target: JSON? = JS.truthy(e["target"]) ? e["target"] : e
    let workRows = JS.arrayOf(e["sets"]).filter { WorkoutModel.phaseForSet($0) == "work" }
    let repsRows = metricRowsForEntry(e, .string("reps"))
    let completed = !repsRows.isEmpty ? repsRows : workRows.filter { WorkoutModel.hasCompletedWork($0) && !WorkoutModel.isWarmupRow($0) }
    let assisted = Exercises.isAssisted(JS.truthy(e["id"]) ? .object(["id": e["id"]!]) : e)
    var best = 0.0, hasUsable = false
    for set in completed {
      let parts: [JSON?] = WorkoutModel.isSideSet(set) ? [set["sides"]["L"], set["sides"]["R"]].filter { $0["done"] == .bool(true) } : [set]
      for p in parts {
        let weight = JS.number(p["w"])
        guard weight.isFinite else { continue }
        if assisted && !(weight > 0) { continue }
        best = hasUsable ? Exercises.betterWeight(e["id"], best, weight) : weight
        hasUsable = true
      }
    }
    if hasUsable { return best }
    let parentMode = WorkoutModel.modeForSet(.object([:]), target)
    let nonReps = workRows.contains { WorkoutModel.modeForSet($0, target) != "reps" }
    let hasWarmup = e["sets"]?.array?.contains(where: WorkoutModel.isWarmupRow) ?? false
    let top = JS.number(e["topW"])
    if parentMode == "reps", !nonReps, !hasWarmup, top.isFinite, best <= 0 || (assisted ? top > 0 && top < best : top > best) { best = top }
    return best
  }
}

/// The calendar helpers of lib/format.js, in the phone's own time zone (as the web's run in the browser's).
public enum Dates {
  /// The zone calendar days are read in: the phone's own. The parity tests pin the one their goldens were written in
  /// (scripts/parity/lib.mjs), for this test's task only, so the oracle and the port read the same days anywhere.
  @TaskLocal public static var zone: TimeZone?
  static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = zone ?? .current; return c }

  /// `new Date(iso + 'T12:00:00')`: noon local time; days past the month's end roll over, as in JavaScript.
  public static func noon(_ iso: String) -> Date? {
    let p = iso.split(separator: "-").compactMap { Int($0) }
    // JavaScript's ISO parser rolls a day 29–31 past the month's end over, but refuses month 13 or day 32.
    guard p.count == 3, (1...12).contains(p[1]), (1...31).contains(p[2]) else { return nil }
    return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
  }

  /// `isoOf(d)`: the local calendar day, YYYY-MM-DD.
  public static func isoOf(_ d: Date) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
  }
  public static func todayISO() -> String { isoOf(Date()) }
  /// format.js weekStartOf: Sunday (0) only when the profile says exactly that, Monday (1) otherwise, whatever is
  /// stored there (an import or another client may carry anything, 1e30 included).
  public static func weekStartOf(_ S: JSON?) -> Int { S["weekStart"] == .number(0) ? 0 : 1 }
}
