import Foundation

/// Finish's "Update <routine>": the structure a workout changed (exercises added or taken out, their order, how many
/// working sets and warm-ups), written back to the routine it came from. Never the logged numbers: weights, reps,
/// ticks and drops belong to the workout. Each session entry knows its place in its routine (`src`, stamped by
/// Live.begin), so a routine that has the same exercise twice maps each one; the routine as it was at the start
/// (`srcRoutines`) is what the update applies to, and a routine changed or deleted since keeps its newer version.
public enum RoutineUpdate {
  public struct Change: Equatable, Sendable {
    public let rid: JSON
    public let name: String
    /// The preview: "Bench press: 2 → 3 sets", "+ Plank, 3 sets", "− Row", "New order: …".
    public let lines: [String]
    /// The routine's exercises at the start, and after.
    public let before: [JSON], after: [JSON]
  }
  public struct Preview: Equatable, Sendable {
    public let changes: [Change]
    /// Routines changed elsewhere since the workout started: left as they are.
    public let stale: [String]
  }

  /// The begin stamps: each entry's place in its routine and the rows it started with; the routines as they were.
  static func stamp(_ entries: [JSON], routines: [JSON]) -> (entries: [JSON], src: Obj) {
    var k: [JSON: Int] = [:]
    let out = entries.map { e -> JSON in
      guard JS.truthy(e["rid"]) else { return e }
      let rid = e["rid"]!, n = k[rid, default: 0]
      k[rid] = n + 1
      let u = units(JS.arrayOf(e["sets"]))
      var o = JS.objectOf(e)
      o["src"] = .object(["k": .num(Double(n)), "work": .num(Double(u.work)), "warm": .num(Double(u.warm))])
      return .object(o)
    }
    var src: Obj = [:]
    for r in routines where JS.truthy(r["id"]) { src[JS.string(r["id"])] = .object(["name": r["name"] ?? .null, "ex": r["ex"] ?? .array([])]) }
    return (out, src)
  }

  /// Working sets and warm-ups, a timed L/R pair counted once.
  static func units(_ rows: [JSON]) -> (work: Int, warm: Int) {
    var work = 0, warm = 0, i = 0
    while i < rows.count {
      let (start, count) = History.setSpanAt(rows, i)
      if WorkoutModel.isWarmupRow(rows[i]) { warm += 1 } else { work += 1 }
      i = start + count
    }
    return (work, warm)
  }

  public static func preview(_ S: JSON, _ A: Obj) -> Preview {
    let ids = JS.arrayOf(A["routineIds"])
    let entries = JS.arrayOf(A["entries"])
    var changes: [Change] = [], stale: [String] = []
    for rid in ids where JS.truthy(rid) {
      guard let src = A["srcRoutines"]?[JS.string(rid)], src != .null else { continue }
      let before = JS.arrayOf(src["ex"])
      guard let now = JS.arrayOf(S["routines"]).first(where: { $0["id"] == rid }) else { continue }   // deleted: nothing to update
      let name = JS.string(now["name"])
      // Its entries in session order; an added exercise belongs to the routine only when the session has just one.
      let mine = entries.filter { $0["rid"] == rid || (ids.count == 1 && !JS.truthy($0["rid"])) }
      var after: [JSON] = [], lines: [String] = [], kept: [Int] = []
      var unreadable = false
      for e in mine {
        let u = units(JS.arrayOf(e["sets"]))
        if let src = e["src"], src != .null {
          // A stamp is ours, but the document can say anything: three whole numbers in range, or no update at all.
          guard let k = count(src["k"], below: before.count), let work = count(src["work"], below: History.maxRows + 1),
                let warm = count(src["warm"], below: History.maxRows + 1) else { unreadable = true; break }
          kept.append(k)
          var item = JS.objectOf(before[k])
          let dWork = u.work - work, dWarm = u.warm - warm
          var parts: [String] = []
          if dWork != 0 {
            let was = History.setCount(before[k])
            let to = Swift.max(1, Swift.min(History.maxRows, was + dWork))
            item["sets"] = .num(Double(to))
            parts.append("\(was) → \(to) sets")
          }
          if dWarm != 0 {
            // From what the session started with (a stored 8 starts five), never the stored number.
            let was = History.warmupCount(before[k])
            let to = Swift.max(0, Swift.min(History.maxPlannedWarmups, was + dWarm))
            item["warmupSets"] = .num(Double(to))
            parts.append("\(was) → \(to) warm-ups")
          }
          if !parts.isEmpty { lines.append("\(Today.exerciseName(e["id"])): \(parts.joined(separator: ", "))") }
          after.append(.object(item))
        } else {
          var item = History.defaultConfig(e["id"], .string(History.modeOf(e["target"])), S)
          item["id"] = e["id"]
          item["sets"] = .num(Double(Swift.max(1, u.work)))
          if u.warm > 0 { item["warmupSets"] = .num(Double(Swift.min(History.maxPlannedWarmups, u.warm))) }
          lines.append("+ \(Today.exerciseName(e["id"])), \(Swift.max(1, u.work)) \(u.work == 1 ? "set" : "sets")")
          after.append(.object(item))
        }
      }
      if unreadable { continue }
      for k in before.indices where !kept.contains(k) { lines.append("− \(Today.exerciseName(before[k]["id"]))") }
      if kept != kept.sorted() { lines.append("New order: " + after.map { Today.exerciseName($0["id"]) }.joined(separator: ", ")) }
      guard !lines.isEmpty else { continue }
      if JS.arrayOf(now["ex"]) != before { stale.append(name); continue }
      changes.append(Change(rid: rid, name: name, lines: lines, before: before, after: after))
    }
    return Preview(changes: changes, stale: stale)
  }

  /// A whole number from 0 to below `n`, or nil (NaN, 1e100, 2.5, a string).
  static func count(_ v: JSON?, below n: Int) -> Int? {
    guard case .number(let d)? = v, d.isFinite, d >= 0, d < Double(n), d == d.rounded() else { return nil }
    return Int(d)
  }

  public struct Applied: Sendable { public let rid: JSON; public let op: JSON }

  /// The changes written into `S` (the state the finish produced), each only onto the routine it was made from; with
  /// the operation that carries it to the server, which applies it under the same condition.
  static func apply(_ S: Obj, _ changes: [Change]) -> (Obj, [Applied]) {
    var out = S, applied: [Applied] = []
    var rs = JS.arrayOf(S["routines"])
    for c in changes {
      guard let i = rs.firstIndex(where: { $0["id"] == c.rid }), JS.arrayOf(rs[i]["ex"]) == c.before else { continue }
      var r = JS.objectOf(rs[i]); r["ex"] = .array(c.after)
      var op = JS.objectOf(Sync.routineSaveOp(original: rs[i], edited: .object(r)))
      op["if"] = .object(["ex": .array(c.before)])
      rs[i] = .object(r)
      applied.append(Applied(rid: c.rid, op: .object(op)))
    }
    out["routines"] = .array(rs)
    return (out, applied)
  }
}
