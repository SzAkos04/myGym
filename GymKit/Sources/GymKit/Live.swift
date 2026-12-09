import Foundation

/// The running session (the web's `S.active`) and what the workout screen does to it: the handlers of
/// frontend/src/views/Workout.jsx and the start/finish of sheets.jsx, as pure functions on the document.
/// Every edit goes through here, so the screen holds no logic of its own (CLAUDE.md, rule 4).
public enum Live {
  /// A new session from today's routines (an empty list is freestyle). sheets.jsx beginWorkout.
  public static func begin(_ S: JSON, routineIds: [JSON], bw: Double?, now: Double, id: String, today: String) -> Obj {
    let built = Session.buildCombinedEntries(S, .array(routineIds))
    let names = built.routines.map { JS.string($0["name"]) }
    return ["id": .string(id), "d": .string(today), "start": .num(now), "routineIds": .array(built.routineIds),
            "name": .string(built.routines.isEmpty ? "Freestyle" : Session.deriveSessionName(names) ?? "Freestyle"),
            "bw": bw.map(JSON.num) ?? .null, "cur": .number(0), "entries": .array(built.entries),
            "workoutView": JS.truthy(S["workoutView"]) ? S["workoutView"]! : .string("cards")]
  }

  static func entries(_ A: Obj) -> [JSON] { JS.arrayOf(A["entries"]) }
  static func withEntry(_ A: Obj, _ idx: Int, _ fn: (inout Obj) -> Void) -> Obj {
    var a = A
    var es = entries(A)
    guard idx >= 0, idx < es.count else { return A }
    var e = JS.objectOf(es[idx])
    fn(&e)
    es[idx] = .object(e)
    a["entries"] = .array(es)
    return a
  }
  static func cfgOf(_ e: Obj) -> JSON { var c = JS.objectOf(e["target"]); c["id"] = e["id"]; return .object(c) }

  /// A typed value in a row. nil clears the field. A weight edit marks the row as typed by hand and
  /// cascades onto the later inherited work sets; typing a duration replaces a plan a hold set aside.
  public static func setField(_ A: Obj, _ idx: Int, _ i: Int, _ field: String, _ v: JSON?) -> Obj {
    withEntry(A, idx) { e in
      var sets = JS.arrayOf(e["sets"])
      guard i >= 0, i < sets.count else { return }
      var row = JS.objectOf(sets[i])
      row[field] = JS.isNullish(v) ? nil : v
      if field == "sec" { row["planSec"] = nil }
      if field == "w" { row["weightOrigin"] = .string(WorkoutModel.weightOriginManual) }
      sets[i] = .object(row)
      if field == "w" { sets = History.cascadeWeight(sets, i, JS.isNullish(v) ? nil : v, backoffStep: e["target"]["backoffStep"]) }
      e["sets"] = .array(sets)
    }
  }

  /// One side of a per-side row: L's weight and reps follow onto R while R is open.
  public static func setSideField(_ A: Obj, _ idx: Int, _ i: Int, _ side: String, _ field: String, _ v: JSON?) -> Obj {
    withEntry(A, idx) { e in
      var sets = JS.arrayOf(e["sets"])
      guard i >= 0, i < sets.count else { return }
      sets[i] = .object(WorkoutModel.setSideFieldMirrored(sets[i], side, field, v))
      e["sets"] = .array(sets)
    }
  }

  /// One more set like the last (a timed per-side exercise adds an L and an R hold).
  /// An exercise added to the running workout (the first one of an empty workout): set up as a freestyle exercise is
  /// on the web (its last session's sets and numbers, else the defaults), no routine of its own.
  public static func addExercise(_ S: JSON, _ A: Obj, _ exId: JSON) -> Obj {
    var cfg = History.defaultConfig(exId, nil, S); cfg["id"] = exId
    var entry: Obj = ["id": exId]
    for (k, v) in Session.buildPlannedEntry(S, .object(History.freestyleConfig(S, .object(cfg))), nil) { entry[k] = v }
    var a = A
    a["entries"] = .array(entries(A) + [.object(entry)])
    return a
  }

  public static func addSet(_ A: Obj, _ idx: Int) -> Obj {
    withEntry(A, idx) { e in
      var sets = JS.arrayOf(e["sets"])
      let l = sets.last
      let t = e["target"]
      let cfg = cfgOf(e)
      let m = History.modeOf(cfg)
      if m == "cardio" {
        var row: Obj = ["done": .bool(false)]
        row["min"] = l != nil ? l["min"] : (JS.truthy(t["min"]) ? t["min"] : .number(20))
        row["speed"] = l != nil ? l["speed"] : (JS.truthy(t["speed"]) ? t["speed"] : .number(8))
        for (k, v) in History.inclineFrom(l) { row[k] = v }
        sets.append(.object(row))
      } else if m == "time" {
        let sec: JSON? = l != nil ? l["sec"] : (JS.truthy(t["sec"]) ? t["sec"] : .number(45))
        let w: JSON? = l != nil ? (JS.truthy(l["w"]) ? l["w"] : .number(0)) : (JS.truthy(t["weight"]) ? t["weight"] : .number(0))
        let row = { (side: String?) -> JSON in var o: Obj = ["done": .bool(false)]; o["sec"] = sec; o["w"] = w; if let side { o["side"] = .string(side) }; return .object(o) }
        if History.isPerSide(cfg) { sets += [row("L"), row("R")] } else { sets.append(row(nil)) }
      } else {
        var row: Obj = ["done": .bool(false)]
        row["w"] = l != nil ? l["w"] : .number(0)
        row["r"] = l != nil ? l["r"] : t["reps"]
        if JS.truthy(l["max"]) { row["max"] = .bool(true) }
        if History.isPerSide(cfg) {
          if let l, WorkoutModel.isSideSet(l) {
            var seed: Obj = [:]
            seed["w"] = l["sides"]["L"]["w"]
            seed["r"] = .num((JS.truthy(l["sides"]["L"]["r"]) ? JS.number(l["sides"]["L"]["r"]) : 0) * 2)
            sets.append(.object(WorkoutModel.makeSideSet(.object(seed))))
          } else {
            sets.append(.object(WorkoutModel.makeSideSet(.object(row))))
          }
        } else {
          sets.append(.object(row))
        }
      }
      e["sets"] = .array(sets)
    }
  }

  /// Removes set `i` (both halves of a per-side hold). nil when it is the last set: one always stays.
  public static func removeSetAt(_ A: Obj, _ idx: Int, _ i: Int) -> Obj? {
    let es = entries(A)
    guard idx >= 0, idx < es.count else { return nil }
    let sets = JS.arrayOf(es[idx]["sets"])
    guard i >= 0, i < sets.count else { return nil }
    let (_, count) = History.setSpanAt(sets, i)
    if sets.count <= count { return nil }
    return withEntry(A, idx) { e in e["sets"] = .array(History.removeRowAt(sets, i)) }
  }

  /// A warm-up set at the end of the warm-ups, ramping toward the first work set.
  public static func addWarmup(_ S: JSON, _ A: Obj, _ idx: Int) -> Obj {
    withEntry(A, idx) { e in
      let cfg = cfgOf(e)
      let m = History.modeOf(cfg)
      let owned = m == "reps" ? Dumbbells.ownedWeightsFor(S, cfg) : nil
      let ramp: JSON = owned.map { .array($0.map(JSON.num)) } ?? .num(Exercises.defaultIncrement(e["id"], S["unit"]))
      e["sets"] = .array(History.insertWarmupRow(JS.arrayOf(e["sets"]), m, .object(JS.objectOf(e["target"])), step: ramp, floor: .num(History.barFloor(S, e["id"]))))
    }
  }

  public struct Tick: Equatable { public let active: Obj; public let checked: Bool; public let exerciseDone: Bool; public let workoutDone: Bool }

  /// A set ticked or unticked (one side of a per-side row with `side`). Stamps when the work happened.
  public static func toggle(_ A: Obj, _ idx: Int, _ i: Int, side: String? = nil, now: Double) -> Tick {
    let old = entries(A)
    guard idx >= 0, idx < old.count, i >= 0, i < JS.arrayOf(old[idx]["sets"]).count else { return Tick(active: A, checked: false, exerciseDone: false, workoutDone: false) }
    var exDone = false, workoutDone = false, checked = false
    let next = withEntry(A, idx) { e in
      var sets = JS.arrayOf(e["sets"])
      var row: Obj
      if let side { row = WorkoutModel.toggleSide(sets[i], side) } else { row = JS.objectOf(sets[i]); row["done"] = .bool(!JS.truthy(row["done"])) }
      checked = JS.truthy(row["done"])
      if side != nil ? row["sides"]?[side!]?["done"] == .bool(true) : checked { row["at"] = .num(now) }
      if checked && !JS.isNullish(row["planSec"]) { row["planSec"] = nil }
      sets[i] = .object(row)
      e["sets"] = .array(sets)
      if checked {
        let units = History.supersetUnits(old)
        let own = units.first { $0.contains(idx) } ?? [idx]
        let unitDone = own.allSatisfy { ui in (ui == idx ? sets : JS.arrayOf(old[ui]["sets"])).allSatisfy { JS.truthy($0["done"]) } }
        if unitDone { workoutDone = Session.nextUnfinishedUnit(old, units, idx) == nil }
        if sets.allSatisfy({ JS.truthy($0["done"]) }) {
          exDone = true
          let top = History.bestWeightForEntry(.object(e))
          e["topW"] = top != 0 && !top.isNaN ? .num(top) : .null
        }
      }
    }
    return Tick(active: next, checked: checked, exerciseDone: exDone, workoutDone: workoutDone)
  }

  public struct Finished { public let state: Obj; public let workout: Obj; public let prs: [JSON]; public let e1prs: [Obj] }

  /// The session saved: records found, the workout appended with its volume, the confirmed weights raised,
  /// the session closed. sheets.jsx doFinishWorkout (a live session; backfill comes with the History screen).
  public static func finish(_ S: Obj, now: Double) -> Finished? {
    guard case .object(let A)? = S["active"] else { return nil }
    let st: JSON = .object(S)
    var prs: [JSON] = [], e1prs: [Obj] = []
    for e in entries(A) {
      let loads = JS.arrayOf(e["sets"]).filter { JS.truthy($0["done"]) && !WorkoutModel.isWarmupRow($0) }.map { JS.number($0["w"]) }.filter { $0 > 0 }
      let mx = loads.isEmpty ? 0 : loads.dropFirst().reduce(loads[0]) { Exercises.betterWeight(e["id"], $0, $1) }
      if Exercises.beatsWeight(e["id"], mx, History.bestWeightFor(st, e["id"], Dumbbells.entryDbLoad(e))) { prs.append(e["id"] ?? .null) }
      if var rec = Session.is1RMRecord(st, e["id"], e), !prs.contains(e["id"] ?? .null) {
        rec["id"] = e["id"]; e1prs.append(rec)
      }
    }
    var w = Session.buildCompletedWorkout(.object(A), end: Session.sessionEnd(.object(A), now: now), prs: prs)
    w["vol"] = .num(History.workoutVolume(.object(w)))
    var out = S
    var exWeights = JS.objectOf(S["exWeights"])
    for e in JS.arrayOf(w["entries"]) {
      let mx = History.bestWeightForEntry(e)
      let key = JS.string(e["id"])
      let cur = JS.truthy(exWeights[key]?["w"]) ? JS.number(exWeights[key]?["w"]) : 0
      if mx > 0 && Exercises.beatsWeight(e["id"], mx, cur) {
        var o: Obj = ["w": .num(mx)]; o["d"] = w["d"]; exWeights[key] = .object(o)
      }
    }
    out["exWeights"] = .object(exWeights)
    out["workouts"] = .array(JS.arrayOf(S["workouts"]) + [.object(w)])
    out["active"] = .null
    // A rotation's pass this workout completed starts the next one (rotation.js refillAfter, as the web does it).
    out = Rotation.refillAfter(out, .object(w), today: Dates.isoOf(Date(timeIntervalSince1970: now / 1000)), now: now).0
    return Finished(state: out, workout: w, prs: prs, e1prs: e1prs)
  }

  /// Every set ticked, both sides of a per-side row, each exercise with the top weight its last tick would have
  /// stamped: lib/backfill.js markAllSetsDone ("Tick all and save").
  public static func markAllSetsDone(_ A: Obj) -> Obj {
    var a = A
    a["entries"] = .array(entries(A).map { e in
      var next = JS.objectOf(e)
      next["sets"] = .array(JS.arrayOf(e["sets"]).map { s -> JSON in
        var o = JS.objectOf(s)
        if WorkoutModel.isSideSet(s) {
          var sides = JS.objectOf(o["sides"])
          for k in ["L", "R"] { var x = JS.objectOf(sides[k]); x["done"] = .bool(true); sides[k] = .object(x) }
          o["sides"] = .object(sides)
          return .object(WorkoutModel.syncSideAggregate(.object(o)))
        }
        o["done"] = .bool(true)
        return .object(o)
      })
      let top = History.bestWeightForEntry(.object(next))
      next["topW"] = top != 0 && !top.isNaN ? .num(top) : .null
      return .object(next)
    })
    return a
  }

  /// The sets nobody started left out ("Discard unfinished and save"); a per-side row with one side done stays.
  /// An exercise left with none is dropped by `finish` (buildCompletedWorkout keeps only exercises with work).
  public static func dropUnfinished(_ A: Obj) -> Obj {
    var a = A
    a["entries"] = .array(entries(A).map { e in
      var o = JS.objectOf(e)
      o["sets"] = .array(JS.arrayOf(e["sets"]).filter(WorkoutModel.hasCompletedWork))
      return .object(o)
    })
    return a
  }

  // MARK: the current set (the workout screen's one panel)

  /// A set on the workout screen: entry, row, and the side of a per-side row.
  public struct Cursor: Equatable, Hashable, Sendable {
    public let idx: Int, i: Int
    public var side: String?
    public init(idx: Int, i: Int, side: String? = nil) { self.idx = idx; self.i = i; self.side = side }
  }

  /// The set to do next: superset units in order, a superset round by round (one set of each exercise in turn),
  /// warm-ups first as the rows are ordered, the left side of a per-side row before the right. nil when all is done.
  public static func nextOpen(_ A: Obj) -> Cursor? {
    let es = entries(A)
    for unit in History.supersetUnits(es) {
      let rounds = unit.map { JS.arrayOf(es[$0]["sets"]).count }.max() ?? 0
      for r in 0..<rounds {
        for idx in unit {
          let sets = JS.arrayOf(es[idx]["sets"])
          guard r < sets.count else { continue }
          let row = sets[r]
          if WorkoutModel.isSideSet(row) {
            for s in ["L", "R"] where row["sides"][s]["done"] != .bool(true) { return Cursor(idx: idx, i: r, side: s) }
          } else if !JS.truthy(row["done"]) {
            return Cursor(idx: idx, i: r)
          }
        }
      }
    }
    return nil
  }

  static func withRows(_ A: Obj, _ idx: Int, _ fn: ([JSON]) -> [JSON]) -> Obj {
    withEntry(A, idx) { e in e["sets"] = .array(fn(JS.arrayOf(e["sets"]))) }
  }
  /// "Make it a warm-up set" / "Count it as a working set" / "One more like this one" (the web's set menu).
  public static func makeWarmup(_ A: Obj, _ idx: Int, _ i: Int) -> Obj { withRows(A, idx) { History.makeWarmupAt($0, i) } }
  public static func makeWork(_ A: Obj, _ idx: Int, _ i: Int) -> Obj { withRows(A, idx) { History.makeWorkAt($0, i) } }
  public static func copySet(_ A: Obj, _ idx: Int, _ i: Int) -> Obj { withRows(A, idx) { History.copyRowAt($0, i) } }

  /// The exercise's note for this session, as typed; blank removes it (finish trims what is kept).
  public static func setNote(_ A: Obj, _ idx: Int, _ text: String) -> Obj {
    withEntry(A, idx) { e in e["note"] = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : .string(text) }
  }
}
