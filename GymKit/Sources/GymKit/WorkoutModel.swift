import Foundation

/// Port of frontend/src/lib/workout-model.js (myGym): what a logged row is — warm-up or work, straight,
/// drop-set or rest-pause, to failure, per side — and the edits on it. Same names, same answers: the parity
/// tests (Parity/workout-model.json) hold every function to the JavaScript's output on generated rows.
public enum WorkoutModel {
  static let modes = ["reps", "time", "cardio"]
  public static let weightOriginManual = "manual"

  // MARK: phase

  static func normalizedPhase(_ value: JSON?, fallback: JSON? = nil) -> String {
    let t = JS.token(value)
    if t == "warmup" || t == "warm-up" || t == "warm_up" { return "warmup" }
    if t == "work" { return "work" }
    return (fallback ?? .string("work")) == .string("warmup") ? "warmup" : "work"
  }

  /// A row's phase. An explicit phase wins over the legacy warmup boolean.
  public static func phaseForSet(_ set: JSON?, fallback: JSON? = nil) -> String {
    let s = JS.objectOf(set)
    if let p = s["phase"], p != .null, p != .string("") { return normalizedPhase(p, fallback: fallback) }
    return s["warmup"] == .bool(true) ? "warmup" : normalizedPhase(nil, fallback: fallback)
  }

  public static func isWarmupRow(_ set: JSON?) -> Bool { phaseForSet(set) == "warmup" }
  /// A set's number as the live workout and History show it: warm-ups W1, W2…, work sets from 1, a timed L/R pair one set.
  public static func setNumber(_ sets: [JSON], _ i: Int) -> String {
    let warm = isWarmupRow(sets[i])
    let n = sets.prefix(i + 1).filter { isWarmupRow($0) == warm }.count
    let shown = JS.truthy(sets[i]["side"]) ? (n + 1) / 2 : n
    return warm ? "W\(shown)" : "\(shown)"
  }

  // MARK: drop-sets, rest-pause, failure

  public static func setType(_ set: JSON?) -> String {
    let t = JS.objectOf(set)["type"]
    return t == .string("dropset") || t == .string("restpause") ? t!.string! : "straight"
  }
  public static func isDropSet(_ set: JSON?) -> Bool { setType(set) == "dropset" }
  public static func isRestPauseSet(_ set: JSON?) -> Bool { setType(set) == "restpause" }

  public static func isFailureSet(_ set: JSON?) -> Bool {
    let s = JS.objectOf(set)
    return s["failure"] == .bool(true) && !isWarmupRow(.object(s))
  }

  public static func toggleFailure(_ set: JSON?) -> Obj {
    var out = JS.objectOf(set)
    if out["failure"] == .bool(true) { out["failure"] = nil } else { out["failure"] = .bool(true) }
    return out
  }

  public static func dropsOf(_ set: JSON?) -> [JSON] {
    let s = JS.objectOf(set)
    return isDropSet(.object(s)) ? JS.arrayOf(s["drops"]) : []
  }

  public static func clustersOf(_ set: JSON?) -> [JSON] {
    let s = JS.objectOf(set)
    return isRestPauseSet(.object(s)) ? JS.arrayOf(s["clusters"]) : []
  }

  static func dropVolume(_ drops: [JSON]) -> Double {
    drops.reduce(0) { $0 + JS.or0(Optional($1)["w"]) * JS.or0(Optional($1)["r"]) }
  }

  /// Weight × reps of a drop-set's drops (a rest-pause row's own `r` is already its total).
  public static func extraVolumeOf(_ set: JSON?) -> Double {
    let s = JS.objectOf(set)
    if isSideSet(.object(s)) {
      let sides = s["sides"]
      return dropVolume(dropsOf(sides["L"])) + dropVolume(dropsOf(sides["R"]))
    }
    return dropVolume(dropsOf(.object(s)))
  }

  public static func addDrop(_ set: JSON?, _ drop: JSON?) -> Obj {
    var o = JS.objectOf(set)
    let prev = JS.arrayOf(o["drops"])
    o["type"] = .string("dropset")
    o["drops"] = .array(prev + [.object(["w": .num(JS.or0(drop["w"])), "r": .num(JS.or0(drop["r"]))])])
    return o
  }

  public static func addCluster(_ set: JSON?, _ cluster: JSON?) -> Obj {
    var o = JS.objectOf(set)
    let prev = JS.arrayOf(o["clusters"])
    o["type"] = .string("restpause")
    o["clusters"] = .array(prev + [.object(["r": .num(JS.or0(cluster["r"])), "restSec": .num(JS.or0(cluster["restSec"]))])])
    return o
  }

  public static func removeDropAt(_ set: JSON?, _ i: Int) -> Obj { removeAt(set, i, key: "drops") }
  public static func removeClusterAt(_ set: JSON?, _ i: Int) -> Obj { removeAt(set, i, key: "clusters") }
  static func removeAt(_ set: JSON?, _ i: Int, key: String) -> Obj {
    var o = JS.objectOf(set)
    var list = JS.arrayOf(o[key])
    if i >= 0, i < list.count { list.remove(at: i) }
    o[key] = .array(list)
    if list.isEmpty { o["type"] = .string("straight") }
    return o
  }

  public static func setDropAt(_ set: JSON?, _ i: Int, _ patch: Obj) -> JSON? { patchAt(set, i, patch, key: "drops") }
  public static func setClusterAt(_ set: JSON?, _ i: Int, _ patch: Obj) -> JSON? { patchAt(set, i, patch, key: "clusters") }
  static func patchAt(_ set: JSON?, _ i: Int, _ patch: Obj, key: String) -> JSON? {
    var o = JS.objectOf(set)
    var list = JS.arrayOf(o[key])
    guard i >= 0, i < list.count, JS.truthy(list[i]) else { return set }
    var item = JS.objectOf(list[i])
    for (k, v) in patch { item[k] = v }
    list[i] = .object(item)
    o[key] = .array(list)
    return .object(o)
  }

  /// The next drop's weight: pct% lighter than the previous, on a weight you can load. `grid` is a weight step
  /// (5 → 80 kg, not 80.5); `gridFn` snaps onto the plates you own (plates.js dropGrid). Never at or above `prev`.
  public static func nextDropWeight(_ prevWeight: JSON?, _ pct: JSON? = nil, grid: JSON? = nil, gridFn: ((Double) -> Double)? = nil) -> Double {
    let p = Swift.min(90, Swift.max(1, nanOr(JS.number(pct ?? .number(20)), 20)))
    let prev = JS.max(0, JS.or0(prevWeight))
    let raw = prev * (1 - p / 100)
    let tidy = { (w: Double) in JS.round(w * 1000) / 1000 }
    if let gridFn {
      let w = gridFn(raw)
      if w.isFinite, w >= 0 { return tidy(w) }
    } else if JS.number(grid) > 0 {
      let step = JS.number(grid)
      var w = JS.round(raw / step) * step
      if prev > 0, w >= prev { w = prev - step }
      return tidy(JS.max(0, w))
    }
    return JS.round(raw * 2) / 2
  }
  /// `Number(x) || fallback`.
  static func nanOr(_ x: Double, _ fallback: Double) -> Double { x.isNaN || x == 0 ? fallback : x }

  public static func nextBurstReps(_ prevReps: JSON?) -> Double { JS.max(1, JS.round(JS.or0(prevReps) / 2)) }

  /// A rest-pause total split into roughly halving bursts that add back up to it: 12 → [6, 3, 2, 1].
  public static func splitBurstReps(_ total: JSON?) -> [Double] {
    var bursts: [Double] = []
    var remaining = JS.max(0, JS.round(JS.or0(total)))
    while remaining > 0 {
      let burst = Swift.min(remaining, nextBurstReps(.number(remaining)))
      bursts.append(burst)
      remaining -= burst
    }
    return bursts
  }

  // MARK: per side

  public static func isSideSet(_ set: JSON?) -> Bool {
    let s = JS.objectOf(set)
    guard let sides = s["sides"], JS.truthy(sides) else { return false }
    if case .object = sides {} else { return false }
    return JS.truthy(sides["L"]) && JS.truthy(sides["R"])
  }

  /// Includes a completed limb even when its partner is still unchecked.
  public static func hasCompletedWork(_ set: JSON?) -> Bool {
    if isSideSet(set) { return set["sides"]["L"]["done"] == .bool(true) || set["sides"]["R"]["done"] == .bool(true) }
    return set["done"] == .bool(true)
  }

  /// Actual completed load × reps (both sides, and a drop-set's drops).
  public static func completedVolumeOf(_ set: JSON?) -> Double {
    if isSideSet(set) { return completedVolumeOf(set["sides"]["L"]) + completedVolumeOf(set["sides"]["R"]) }
    guard JS.truthy(set["done"]) else { return 0 }
    return JS.or0(set["w"]) * JS.or0(set["r"]) + extraVolumeOf(set)
  }

  static func sideOf(_ value: JSON?) -> Obj {
    let v = JS.objectOf(value)
    var out: Obj = ["w": .num(JS.or0(v["w"])), "r": .num(JS.or0(v["r"])), "done": .bool(v["done"] == .bool(true))]
    if !JS.isNullish(v["rir"]) { out["rir"] = v["rir"] }
    if !JS.isNullish(v["rpe"]) { out["rpe"] = v["rpe"] }
    if v["weightOrigin"] == .string(weightOriginManual) { out["weightOrigin"] = .string(weightOriginManual) }
    if v["type"] == .string("dropset") || v["type"] == .string("restpause") { out["type"] = v["type"] }
    if case .array? = v["drops"] { out["drops"] = v["drops"] }
    if case .array? = v["clusters"] { out["clusters"] = v["clusters"] }
    return out
  }

  /// A per-side row from a plain one: each side half the reps at the same weight, nothing done yet.
  public static func makeSideSet(_ row: JSON? = nil) -> Obj {
    var next = JS.objectOf(row)
    let half = JS.round(JS.or0(next["r"]) / 2)
    let w = JS.or0(next["w"])
    let side: JSON = .object(["w": .num(w), "r": .num(half), "done": .bool(false)])
    next["sides"] = .object(["L": side, "R": side])
    next["rir"] = nil; next["rpe"] = nil
    return syncSideAggregate(.object(next))
  }

  /// The row's scalar mirror (r = L+R, w = the heavier, done = both) recomputed from its two sides.
  public static func syncSideAggregate(_ row: JSON?) -> Obj {
    var out = JS.objectOf(row)
    guard isSideSet(.object(out)) else { return out }
    let L = sideOf(out["sides"]["L"]), R = sideOf(out["sides"]["R"])
    out["sides"] = .object(["L": .object(L), "R": .object(R)])
    out["r"] = .num(JS.number(L["r"]) + JS.number(R["r"]))
    out["w"] = .num(JS.max(JS.number(L["w"]), JS.number(R["w"])))
    out["done"] = .bool(L["done"] == .bool(true) && R["done"] == .bool(true))
    out["rir"] = nil; out["rpe"] = nil
    let rirs = [L["rir"], R["rir"]].filter { !JS.isNullish($0) }
    let rpes = [L["rpe"], R["rpe"]].filter { !JS.isNullish($0) }
    if !rirs.isEmpty { out["rir"] = .num(JS.min(rirs.map(JS.number))) }
    else if !rpes.isEmpty { out["rpe"] = .num(JS.max(rpes.map(JS.number))) }
    out["drops"] = nil; out["clusters"] = nil; out["type"] = nil
    let lt = setType(.object(L)), sideType = lt != "straight" ? lt : setType(.object(R))
    if sideType != "straight" { out["type"] = .string(sideType) }
    return out
  }

  /// One field on one side ('L' | 'R'), the aggregate resynced. A null effort clears it.
  public static func setSideField(_ row: JSON?, _ side: String, _ field: String, _ value: JSON?) -> Obj {
    let base = JS.objectOf(row)
    guard isSideSet(.object(base)), side == "L" || side == "R" else { return base }
    var cur = sideOf(base["sides"][side])
    if JS.isNullish(value) && (field == "rir" || field == "rpe") { cur[field] = nil } else { cur[field] = value }
    return syncSideAggregate(.object(withSide(base, side, cur)))
  }

  static func withSide(_ base: Obj, _ side: String, _ value: Obj) -> Obj {
    var b = base
    var sides = JS.objectOf(base["sides"])
    sides[side] = .object(value)
    b["sides"] = .object(sides)
    return b
  }

  /// A weight or reps typed on L follows onto R while R is not ticked yet.
  public static func sideFollows(_ row: JSON?, _ side: String, _ field: String) -> Bool {
    let base = JS.objectOf(row)
    return side == "L" && (field == "w" || field == "r") && isSideSet(.object(base)) && base["sides"]["R"]["done"] != .bool(true)
  }

  public static func setSideFieldMirrored(_ row: JSON?, _ side: String, _ field: String, _ value: JSON?) -> Obj {
    let next = setSideField(row, side, field, value)
    return sideFollows(row, side, field) ? setSideField(.object(next), "R", field, value) : next
  }

  public static func toggleSide(_ row: JSON?, _ side: String) -> Obj {
    let base = JS.objectOf(row)
    guard isSideSet(.object(base)), side == "L" || side == "R" else { return base }
    var cur = sideOf(base["sides"][side])
    cur["done"] = .bool(cur["done"] != .bool(true))
    return syncSideAggregate(.object(withSide(base, side, cur)))
  }

  static func patchSide(_ row: JSON?, _ side: String, _ fn: (Obj) -> Obj) -> Obj {
    let base = JS.objectOf(row)
    guard isSideSet(.object(base)), side == "L" || side == "R" else { return base }
    return syncSideAggregate(.object(withSide(base, side, fn(sideOf(base["sides"][side])))))
  }

  static func patchBothSides(_ row: JSON?, _ fn: (Obj) -> Obj) -> Obj {
    var base = JS.objectOf(row)
    guard isSideSet(.object(base)) else { return base }
    base["sides"] = .object(["L": .object(fn(sideOf(base["sides"]["L"]))), "R": .object(fn(sideOf(base["sides"]["R"])))])
    return syncSideAggregate(.object(base))
  }

  /// A drop on both sides, each from its own side's weight and reps.
  public static func addSideDrop(_ row: JSON?, _ pct: JSON? = nil, grid: JSON? = nil, gridFn: ((Double) -> Double)? = nil) -> Obj {
    patchBothSides(row) { side in
      let drops = dropsOf(.object(side))
      let base = drops.isEmpty ? (JS.truthy(side["w"]) ? side["w"] : .number(0)) : Optional(drops[drops.count - 1])["w"]
      return addDrop(.object(side), .object(["w": .num(nextDropWeight(base, pct, grid: grid, gridFn: gridFn)), "r": side["r"] ?? .null]))
    }
  }
  public static func removeSideDropAt(_ row: JSON?, _ i: Int) -> Obj { patchBothSides(row) { removeDropAt(.object($0), i) } }
  public static func setSideDropAt(_ row: JSON?, _ side: String, _ i: Int, _ patch: Obj) -> Obj {
    patchSide(row, side) { JS.objectOf(setDropAt(.object($0), i, patch)) }
  }

  /// A rest-pause burst on both sides; each side's own `r` grows by it (a rest-pause `r` is the running total).
  public static func addSideCluster(_ row: JSON?, _ restSec: JSON? = nil) -> Obj {
    patchBothSides(row) { side in
      let clusters = clustersOf(.object(side))
      let base = clusters.isEmpty ? (JS.truthy(side["r"]) ? side["r"] : .number(0)) : Optional(clusters[clusters.count - 1])["r"]
      let added = nextBurstReps(base)
      var o = addCluster(.object(side), .object(["r": .num(added), "restSec": restSec ?? .null].compactMapValues { $0 }))
      o["r"] = .num(orZero(side["r"]) + added)
      return o
    }
  }
  public static func removeSideClusterAt(_ row: JSON?, _ i: Int) -> Obj {
    patchBothSides(row) { side in
      let c = clustersOf(.object(side))
      let removed: JSON? = i >= 0 && i < c.count && JS.truthy(Optional(c[i])["r"]) ? Optional(c[i])["r"] : .number(0)
      var o = removeClusterAt(.object(side), i)
      o["r"] = .num(JS.max(0, orZero(side["r"]) - JS.number(removed)))
      return o
    }
  }
  public static func setSideClusterAt(_ row: JSON?, _ side: String, _ i: Int, _ r: JSON?) -> Obj {
    patchSide(row, side) { sd in
      let c = clustersOf(.object(sd))
      let old: JSON? = i >= 0 && i < c.count && JS.truthy(Optional(c[i])["r"]) ? Optional(c[i])["r"] : .number(0)
      let delta = JS.or0(r) - JS.number(old)
      var o = JS.objectOf(setClusterAt(.object(sd), i, r.map { ["r": $0] } ?? [:]))
      if r == nil, i >= 0, i < c.count, JS.truthy(c[i]) { o = removingClusterR(o, i) }
      o["r"] = .num(JS.max(0, orZero(sd["r"]) + delta))
      return o
    }
  }
  /// `{ ...c, r: undefined }`: JSON drops the key.
  static func removingClusterR(_ o: Obj, _ i: Int) -> Obj {
    var o = o
    var list = JS.arrayOf(o["clusters"])
    var item = JS.objectOf(list[i]); item["r"] = nil; list[i] = .object(item)
    o["clusters"] = .array(list)
    return o
  }
  /// `(x || 0)` used as a number.
  static func orZero(_ v: JSON?) -> Double { JS.truthy(v) ? JS.number(v) : 0 }

  // MARK: modes

  public static func normalizeMode(_ value: JSON?, fallback: JSON? = nil) -> String {
    let t = JS.token(value)
    if modes.contains(t) { return t }
    let f = fallback ?? .string("reps")
    if let s = f.string, modes.contains(s) { return s }
    return "reps"
  }

  static func modeFromUnit(_ value: JSON?) -> String? {
    switch JS.token(value) {
    case "rep", "reps", "repetition", "repetitions": "reps"
    case "sec", "secs", "second", "seconds": "time"
    case "min", "mins", "minute", "minutes": "cardio"
    default: nil
    }
  }

  static func explicitMode(_ source: JSON?) -> String? {
    let o = JS.objectOf(source)
    let t = JS.token(o["mode"])
    return modes.contains(t) ? t : modeFromUnit(o["unit"])
  }

  static func inferredMode(_ source: JSON?) -> String? {
    let v = JS.objectOf(source)
    if let e = explicitMode(.object(v)) { return e }
    let m = JS.truthy(v["mode"]) ? JS.string(v["mode"]) : ""
    if m.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "amrap" { return "reps" }
    if !JS.isNullish(v["min"]) || !JS.isNullish(v["speed"]) { return "cardio" }
    if !JS.isNullish(v["sec"]) || !JS.isNullish(v["seconds"]) || !JS.isNullish(v["durationSec"]) { return "time" }
    if !JS.isNullish(v["r"]) || !JS.isNullish(v["reps"]) || !JS.isNullish(v["actualReps"]) { return "reps" }
    return nil
  }

  /// One row's mode: explicit row, parent target, then legacy result fields.
  public static func modeForSet(_ set: JSON?, _ target: JSON? = nil) -> String {
    explicitMode(set) ?? inferredMode(target) ?? inferredMode(set) ?? "reps"
  }

  /// One mode for an entry; mixed work-row modes give nil.
  public static func modeForEntry(_ entry: JSON?, fallback: JSON? = nil) -> String? {
    let source = JS.objectOf(entry)
    let target: JSON = .object(JS.objectOf(JS.truthy(source["target"]) ? source["target"] : .object(source)))
    let sets = JS.arrayOf(source["sets"])
    let work = sets.filter { !isWarmupRow($0) }
    let observed = work.isEmpty ? sets : work
    var modes: [String] = []
    for s in observed { let m = modeForSet(s, target); if !modes.contains(m) { modes.append(m) } }
    if modes.count > 1 { return nil }
    if modes.count == 1 { return modes[0] }
    if let t = inferredMode(target) { return t }
    return JS.isNullish(fallback) ? modeForSet(.object(source), target) : normalizeMode(fallback)
  }
}
