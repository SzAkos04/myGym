import Foundation

/// Port of frontend/src/lib/queue.js and rotation.js (myGym): routines in a loop instead of on weekdays. `S.rotation`
/// is the loop ({ id, sequence, label }); `S.queue` is the pass running now ({ ids, since, startsOn, label,
/// rotationId, strict? }): its sessions are done in order, the first not done is today's. When a pass is done the
/// next one starts, rotated so it picks up after the last session done. The web's functions mutate S in place; these
/// return the new state. Held to the JavaScript by Parity/rotation.json.
public enum Rotation {
  static func routineIdsOf(_ w: JSON?) -> [JSON] {
    if let a = w["routineIds"]?.array { return a }
    return JS.truthy(w["routineId"]) ? [w["routineId"]!] : []
  }
  static func nameParts(_ w: JSON?) -> [String] { (JS.truthy(w["name"]) ? JS.string(w["name"]) : "").components(separatedBy: " + ") }
  static func routines(_ S: JSON?) -> [JSON] { JS.arrayOf(S["routines"]) }
  static func exists(_ S: JSON?, _ id: JSON) -> Bool { routines(S).contains { $0["id"] == id } }
  static func dedupe(_ xs: [JSON]) -> [JSON] { xs.enumerated().filter { i, x in xs.firstIndex(of: x) == i }.map(\.element) }
  static func dayAfter(_ iso: String?) -> String {
    guard let iso, let d = Dates.noon(iso), let n = Dates.calendar.date(byAdding: .day, value: 1, to: d) else { return "NaN-NaN-NaN" }
    return Dates.isoOf(n)
  }

  // MARK: queue.js

  /// The pass, cleaned: its routines that still exist, once each; nil without one.
  public static func queueOf(_ S: JSON?) -> Obj? {
    guard case .object(var q)? = S["queue"], let raw = q["ids"]?.array else { return nil }
    let ids = dedupe(raw).filter { exists(S, $0) }
    guard !ids.isEmpty else { return nil }
    q["ids"] = .array(ids)
    if q["startsOn"]?.string == nil {
      let since = JS.truthy(q["since"]) ? JS.number(q["since"]) : 0
      q["startsOn"] = .string(since.isFinite && abs(since) <= 8.64e15 ? Dates.isoOf(Date(timeIntervalSince1970: since / 1000)) : "NaN-NaN-NaN")
    }
    return q
  }
  static func ids(_ q: Obj) -> [JSON] { JS.arrayOf(q["ids"]) }
  static func startsOn(_ q: Obj) -> String { q["startsOn"]?.string ?? "" }

  static func counts(_ S: JSON?, _ q: Obj, _ w: JSON, _ id: JSON) -> Bool {
    guard routineIdsOf(w).contains(id) else { return false }
    let start = JS.isNullish(w["start"]) ? 0 : JS.number(w["start"])
    if start >= JS.number(q["since"]) { return true }
    guard q["strict"] != .bool(true), (JS.truthy(w["d"]) ? JS.string(w["d"]) : "") >= startsOn(q) else { return false }
    guard let name = routines(S).first(where: { $0["id"] == id })?["name"]?.string else { return false }
    return nameParts(w).contains(name)
  }
  static func isDone(_ S: JSON?, _ q: Obj, _ id: JSON) -> Bool { JS.arrayOf(S["workouts"]).contains { counts(S, q, $0, id) } }

  public static func queueDone(_ S: JSON?) -> [JSON] { queueOf(S).map { q in ids(q).filter { isDone(S, q, $0) } } ?? [] }
  public static func queueRemaining(_ S: JSON?) -> [JSON] { queueOf(S).map { q in ids(q).filter { !isDone(S, q, $0) } } ?? [] }

  static func activePins(_ S: JSON?, _ remaining: [JSON], _ today: String) -> [(iso: String, id: JSON)] {
    JS.objectOf(S["dayPlan"]).filter { $0.key >= today && remaining.contains($0.value) }.map { ($0.key, $0.value) }.sorted { $0.iso < $1.iso }
  }
  static func nextOn(_ S: JSON?, _ remaining: [JSON], _ on: String, _ today: String) -> JSON? {
    let pins = activePins(S, remaining, today)
    if let here = pins.first(where: { $0.iso == on }) { return here.id }
    return remaining.first { id in !pins.contains { $0.id == id } }
  }

  /// The session of the pass for day `iso`: only on today (or the pass's first day, if later); nil otherwise.
  public static func queueNext(_ S: JSON?, _ iso: String, _ today: String) -> JSON? {
    guard let q = queueOf(S) else { return nil }
    let on = today > startsOn(q) ? today : startsOn(q)
    guard iso == on else { return nil }
    return nextOn(S, queueRemaining(S), on, today)
  }

  public static func queueLiveOn(_ S: JSON?, _ iso: String, _ today: String) -> Bool {
    guard let q = queueOf(S) else { return false }
    return iso == (today > startsOn(q) ? today : startsOn(q)) && !queueRemaining(S).isEmpty
  }

  /// 'done' | 'open' for a date override naming a session of the pass (a pin); nil otherwise.
  public static func pinState(_ S: JSON?, _ id: JSON?) -> String? {
    guard let q = queueOf(S), let id, JS.truthy(id), ids(q).contains(id) else { return nil }
    return isDone(S, q, id) ? "done" : "open"
  }

  public struct Item: Equatable, Sendable { public let id: JSON; public let name: String; public let state: String; public let on: String? }
  public struct View: Equatable, Sendable {
    public let label: String; public let items: [Item]; public let remaining: [JSON]; public let complete: Bool
    public let startsOn: String; public let waiting: Bool
  }

  /// The pass as Plan shows it: each session done, next, pinned to a day, or later.
  public static func queueView(_ S: JSON?, _ today: String) -> View? {
    guard let q = queueOf(S) else { return nil }
    let remaining = queueRemaining(S)
    let on = today > startsOn(q) ? today : startsOn(q)
    let next = nextOn(S, remaining, on, today)
    let pins = activePins(S, remaining, today)
    let items = ids(q).map { id -> Item in
      let name = routines(S).first { $0["id"] == id }?["name"].map(JS.string) ?? JS.string(id)
      let pin = id != next ? pins.first { $0.id == id && $0.iso != on } : nil
      let state = !remaining.contains(id) ? "done" : id == next ? "next" : pin != nil ? "pinned" : "later"
      return Item(id: id, name: name, state: state, on: pin?.iso)
    }
    return View(label: JS.truthy(q["label"]) ? JS.string(q["label"]) : "", items: items, remaining: remaining,
                complete: remaining.isEmpty, startsOn: startsOn(q), waiting: today < startsOn(q))
  }

  /// "This week" on Home: workouts done and planned, a pass counting each of its sessions once.
  public static func weekTally(_ S: JSON?, _ today: String) -> (done: Int, planned: Int) {
    let first = Plan.order(S).first ?? 1
    let key = { (iso: String?) in Dates.weekStart(iso, first) }
    let thisWeek = JS.arrayOf(S["workouts"]).enumerated().filter { key($0.element["d"]?.string) == key(today) }
    let q0 = queueOf(S)
    let q = q0 != nil && today >= startsOn(q0!) ? q0 : nil
    let rawQueueIds = JS.arrayOf(S["queue"]["ids"])
    let unqueued = { (id: JSON) in !(q != nil && rawQueueIds.contains(id)) }
    let ownIds = { (v: JSON) -> [JSON] in (v.array ?? (v == .null ? [] : [v])).filter { exists(S, $0) && unqueued($0) } }
    let ownDays = JS.objectOf(S["week"]).values.filter { !ownIds($0).isEmpty }.count
    guard let q else { return (thisWeek.count, ownDays) }
    let ws = JS.arrayOf(S["workouts"])
    let chrono = { (a: Int, b: Int) -> Bool in
      let da = JS.truthy(ws[a]["d"]) ? JS.string(ws[a]["d"]) : "", db = JS.truthy(ws[b]["d"]) ? JS.string(ws[b]["d"]) : ""
      if da != db { return da < db }
      let sa = JS.truthy(ws[a]["start"]) ? JS.number(ws[a]["start"]) : 0, sb = JS.truthy(ws[b]["start"]) ? JS.number(ws[b]["start"]) : 0
      return sa != sb ? sa < sb : a < b
    }
    let credited = Set(ids(q).compactMap { id in ws.indices.filter { counts(S, q, ws[$0], id) }.sorted(by: chrono).first })
    let other = thisWeek.filter { !credited.contains($0.offset) || routineIdsOf($0.element).contains(where: unqueued) }.count
    return (queueDone(S).count + other, ids(q).count + ownDays)
  }

  /// The routines planned for a date, in merge order (history.js effectiveRoutineIds): a date override, else the
  /// pass's session on its day (a pin naming one counts), then the weekday's own routines that are not in the pass.
  public static func effectiveRoutineIds(_ S: JSON?, _ iso: String, today: String) -> [JSON] {
    let ov = S["dayPlan"][iso]
    if ov == .string("rest") { return [] }
    let pin = pinState(S, ov)
    if pin == nil, let ov, JS.truthy(ov), exists(S, ov) { return [ov] }
    guard let day = Dates.noon(iso) else { return [] }
    let wd = Dates.calendar.component(.weekday, from: day) - 1
    let raw = S["week"][String(wd)]
    let weekday = (JS.truthy(raw) ? (raw!.array ?? [raw!]) : []).filter { exists(S, $0) }
    let q: JSON? = pin == "open" ? ov : queueNext(S, iso, today)
    let qids = JS.arrayOf(S["queue"]["ids"])
    let own = q != nil || queueLiveOn(S, iso, today) ? weekday.filter { !qids.contains($0) } : weekday
    return q.map { [$0] + own } ?? own
  }

  // MARK: rotation.js

  public static func scheduleModeOf(_ S: JSON?) -> String { queueOf(S) != nil || S["scheduleMode"] == .string("rotation") ? "rotation" : "week" }
  public static func queueRecovery(_ S: JSON?) -> Bool { !JS.isNullish(S["queue"]) && queueOf(S) == nil }

  /// Whose the live pass is (Plan.jsx `managed` / `external`): this app's when its rotationId is the saved loop's,
  /// a coach's (or another app's) otherwise. Only adoption, said so, makes a coach's pass this app's.
  public enum Ownership: Sendable, Equatable { case none, managed, external }
  public static func ownership(_ S: JSON?) -> Ownership {
    guard let q = queueOf(S) else { return .none }
    return JS.truthy(S["rotation"]) && q["rotationId"] == S["rotation"]["id"] ? .managed : .external
  }
  /// What Plan lists: the live pass when there is one (its order and states are the truth), else the saved loop.
  public static func loopIds(_ S: JSON?) -> [JSON] { queueOf(S).map(ids) ?? rotationIds(S) }
  /// Adopting a coach's pass overwrites a different loop of your own: the confirmation says so.
  public static func adoptionReplacesOwn(_ S: JSON?) -> Bool {
    let own = JS.arrayOf(S["rotation"]["sequence"])
    return !own.isEmpty && own != loopIds(S)
  }
  /// The last routine taken out: the pass stops, the loop is kept empty, Cyclic stays chosen (Plan.jsx setSeq([])).
  public static func emptyLoop(_ s: Obj, today: String) -> Obj {
    var o = stopPass(s, today: today)
    if case .object(var r)? = o["rotation"] { r["sequence"] = .array([]); o["rotation"] = .object(r) }
    o["scheduleMode"] = .string("rotation")
    return o
  }
  /// "Discard it": a queue that cannot be read goes, and with it Cyclic (no pass would be left to show).
  public static func discardRecovery(_ s: Obj) -> Obj {
    guard queueRecovery(.object(s)) else { return s }
    var o = s
    o["queue"] = .null; o["scheduleMode"] = .string("week")
    return o
  }

  /// The round's status line (QueueRow.jsx): complete, waiting for its first day, the next session (today when the
  /// today row offers it), or the soonest pinned one.
  public enum RoundStatus: Sendable, Equatable { case complete, waiting(String), today(String), next(String), pinned(String, String) }
  public static func roundStatus(_ S: JSON?, _ today: String) -> RoundStatus? {
    guard let v = queueView(S, today) else { return nil }
    if v.complete { return .complete }
    if v.waiting { return .waiting(v.startsOn) }
    if let next = v.items.first(where: { $0.state == "next" }) {
      return effectiveRoutineIds(S, today, today: today).contains(next.id) ? .today(next.name) : .next(next.name)
    }
    return v.items.filter { $0.state == "pinned" }.min { ($0.on ?? "") < ($1.on ?? "") }.map { .pinned($0.name, $0.on ?? "") }
  }

  /// The loop's routines that still exist, once each.
  public static func rotationIds(_ S: JSON?) -> [JSON] {
    dedupe(JS.arrayOf(S["rotation"]["sequence"])).filter { exists(S, $0) }
  }

  static func newPass(_ ids: [JSON], _ label: JSON, _ rotationId: JSON?, _ startsOn: String, _ since: Double) -> Obj {
    var o: Obj = ["ids": .array(ids), "since": .num(since), "startsOn": .string(startsOn), "label": label]
    o["rotationId"] = rotationId
    return o
  }
  static func creditWindow(_ s: Obj, _ q: Obj) -> [JSON] {
    JS.arrayOf(s["workouts"]).filter { w in
      (JS.truthy(w["d"]) ? JS.string(w["d"]) : "") >= startsOn(q) && routineIdsOf(w).contains { ids(q).contains($0) }
    }
  }
  static func sinceAfter(_ s: Obj, _ q: Obj, _ now: Double) -> Double {
    JS.max([now] + creditWindow(s, q).map { (JS.isNullish($0["start"]) ? 0 : JS.number($0["start"])) + 1 })
  }
  static func sweepPins(_ s: inout Obj, _ ids: [JSON], _ today: String) {
    guard !ids.isEmpty, case .object(var dp)? = s["dayPlan"] else { return }
    for (iso, v) in dp where iso >= today && ids.contains(v) { dp[iso] = nil }
    s["dayPlan"] = .object(dp)
  }
  static func label(_ s: Obj) -> JSON { JS.truthy(s["rotation"]["label"]) ? s["rotation"]["label"]! : .string("") }
  static func lastCreditDay(_ s: Obj) -> String? {
    guard let q = queueOf(.object(s)) else { return nil }
    return creditWindow(s, q).compactMap { $0["d"]?.string }.sorted().last
  }

  public static func startPass(_ s: Obj, today: String, now: Double) -> (Obj, Bool) {
    let ids = rotationIds(.object(s))
    guard !ids.isEmpty else { return (s, false) }
    var o = s
    o["queue"] = .object(newPass(ids, label(s), s["rotation"]["id"], today, now))
    return (o, true)
  }

  /// The loop saved (edited on Plan). `newId` names a loop that had no id yet (the web's uid()).
  public static func saveRotation(_ s: Obj, ids: [JSON], label lbl: JSON, today: String, now: Double, newId: String) -> Obj {
    guard !ids.isEmpty else { return s }
    var o = s
    let prev = queueOf(.object(s))
    let rid: JSON = JS.isNullish(s["rotation"]["id"]) ? .string(newId) : s["rotation"]["id"]!
    o["rotation"] = .object(["id": rid, "sequence": .array(ids), "label": lbl])
    var queue: Obj = ["ids": .array(ids), "since": prev?["since"] ?? .num(now), "startsOn": prev?["startsOn"] ?? .string(today), "label": lbl, "rotationId": rid]
    if prev?["strict"] == .bool(true) { queue["strict"] = .bool(true) }
    o["queue"] = .object(queue)
    sweepPins(&o, (prev.map(Rotation.ids) ?? []).filter { !ids.contains($0) }, today)
    if let prev, ids.allSatisfy({ Rotation.ids(prev).contains($0) }), queueView(.object(o), today)?.complete == true, let q = queueOf(.object(o)) {
      let last = lastCreditDay(o)
      sweepPins(&o, Rotation.ids(q), today)
      o["queue"] = .object(newPass(rotationIds(.object(o)), lbl, rid, last.map { dayAfter($0) } ?? today, sinceAfter(o, q, now)))
    }
    return o
  }

  public static func stopPass(_ s: Obj, today: String) -> Obj {
    var o = s
    if let q = queueOf(.object(s)) { sweepPins(&o, ids(q), today) }
    o["queue"] = .null
    return o
  }

  /// "How you train: in a loop."
  public static func chooseRotation(_ s: Obj, today: String, now: Double) -> (Obj, Bool) {
    var o = s
    o["scheduleMode"] = .string("rotation")
    if queueRecovery(.object(o)) || rotationIds(.object(o)).isEmpty { return (o, false) }
    return startPass(o, today: today, now: now)
  }

  /// "How you train: on fixed weekdays." A coach's queue (not this loop's) is left alone.
  public static func chooseFixedWeek(_ s: Obj, today: String) -> Obj {
    var o = s
    let q = queueOf(.object(s))
    let external = q != nil && (!JS.truthy(s["rotation"]) || q!["rotationId"] != s["rotation"]["id"])
    if !external { o = stopPass(o, today: today) }
    o["scheduleMode"] = .string("week")
    return o
  }

  /// "Start over": a new pass from the loop's first session, counting only what is done from now on.
  public static func startNewPass(_ s: Obj, today: String, now: Double) -> Obj {
    guard JS.truthy(s["rotation"]) else { return s }
    let ids = rotationIds(.object(s))
    guard !ids.isEmpty else { return s }
    var o = s
    let q = queueOf(.object(s))
    if let q { sweepPins(&o, Rotation.ids(q), today) }
    let a = s["active"]
    let astart = a?["start"]?.number
    let running = JS.truthy(a) && !JS.truthy(a["backfill"]) && astart != nil && astart!.isFinite && astart! <= now && routineIdsOf(a).contains { ids.contains($0) }
    let since = running ? (q.map { sinceAfter(o, $0, astart!) } ?? astart!) : (q.map { sinceAfter(o, $0, now) } ?? now)
    var p = newPass(ids, label(s), s["rotation"]["id"], today, since)
    p["strict"] = .bool(true)
    o["queue"] = .object(p)
    return o
  }

  static func isCircular(_ ids: [JSON], _ seq: [JSON]) -> Bool {
    guard !ids.isEmpty, ids.count == seq.count, let i = seq.firstIndex(of: ids[0]) else { return false }
    return ids.enumerated().allSatisfy { n, id in seq[(i + n) % seq.count] == id }
  }
  static func rotate(_ seq: [JSON], after: JSON?) -> [JSON] {
    guard let after, let i = seq.firstIndex(of: after) else { return seq }
    return Array(seq[(i + 1)...]) + Array(seq[...i])
  }

  /// After a workout lands: a pass this app runs that is now complete starts the next one, picking up after the last
  /// session done. (true when it did)
  public static func refillAfter(_ s: Obj, _ w: JSON, today: String, now: Double) -> (Obj, Bool) {
    guard let q = queueOf(.object(s)), JS.truthy(q["rotationId"]), JS.truthy(s["rotation"]["id"]), q["rotationId"] == s["rotation"]["id"] else { return (s, false) }
    guard queueView(.object(s), today)?.complete == true else { return (s, false) }
    let seq = rotationIds(.object(s))
    guard isCircular(ids(q), seq) else { return (s, false) }
    let credited = routineIdsOf(w)
    let last = ids(q).filter { credited.contains($0) }.last
    let bound = [w["d"]?.string, lastCreditDay(s)].compactMap { $0 }.filter { !$0.isEmpty }.sorted().last
    var o = s
    sweepPins(&o, ids(q), today)
    o["queue"] = .object(newPass(rotate(seq, after: last), label(s), s["rotation"]["id"], dayAfter(bound), sinceAfter(s, q, now)))
    return (o, true)
  }

  public static func refillIfComplete(_ s: Obj, today: String, now: Double) -> (Obj, Bool) {
    guard let q = queueOf(.object(s)), JS.truthy(q["rotationId"]), JS.truthy(s["rotation"]["id"]), q["rotationId"] == s["rotation"]["id"] else { return (s, false) }
    guard queueView(.object(s), today)?.complete == true else { return (s, false) }
    let window = creditWindow(s, q)
    let last = window.enumerated().sorted { x, y in
      let dx = JS.string(x.element["d"]), dy = JS.string(y.element["d"])
      if dx == dy { let a = JS.number(x.element["start"] ?? .number(0)), b = JS.number(y.element["start"] ?? .number(0)); return a != b ? a < b : x.offset < y.offset }
      return dx < dy
    }.last?.element
    guard let last else { return (s, false) }
    return refillAfter(s, last, today: today, now: now)
  }
}

extension Dates {
  /// format.js weekKey: the day a week starts (first: 0 Sunday, 1 Monday) for `iso`.
  public static func weekStart(_ iso: String?, _ first: Int) -> String {
    guard let iso, let d = noon(iso) else { return "NaN-NaN-NaN" }
    let back = (calendar.component(.weekday, from: d) - 1 - first + 7) % 7
    return calendar.date(byAdding: .day, value: -back, to: d).map(isoOf) ?? "NaN-NaN-NaN"
  }
}
