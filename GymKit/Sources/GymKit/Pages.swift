import Foundation

/// The Exercises screen: the catalogue as the lists show it, search, and one exercise's history.
public enum Library {
  /// Kinds of exercise the fork keeps out of the lists (vite.config.js FORK_HIDDEN_CATEGORIES), unless used.
  public static let hiddenCategories: Set<String> = ["mobility", "stretching", "yoga", "pilates", "combat", "rehab"]

  /// The exercises a profile has ever used (fork-profile.js usedExerciseIds).
  public static func usedIds(_ S: JSON?) -> Set<String> {
    var ids = Set<String>()
    for w in JS.arrayOf(S["workouts"]) { for e in JS.arrayOf(w["entries"]) where !JS.isNullish(e["id"]) { ids.insert(JS.string(e["id"])) } }
    for r in JS.arrayOf(S["routines"]) {
      for x in JS.arrayOf(r["ex"]) {
        let id: JSON? = x.object != nil ? x["id"] : x
        if !JS.isNullish(id) { ids.insert(JS.string(id)) }
      }
    }
    for e in JS.arrayOf(S["active"]["entries"]) where !JS.isNullish(e["id"]) { ids.insert(JS.string(e["id"])) }
    return ids
  }

  /// The profile's own exercises first, then the catalogue without the hidden kinds (exercises.js allExercises).
  public static func listed(_ S: JSON?) -> [Obj] {
    let used = usedIds(S)
    let own = JS.arrayOf(S["customEx"]).compactMap(\.object)
    let ownIds = Set(own.map { JS.string($0["id"]) })
    return own + Catalog.shared.exercises.filter { e in
      let id = JS.string(e["id"])
      return !ownIds.contains(id) && (!hiddenCategories.contains(JS.string(e["cat"])) || used.contains(id))
    }
  }

  /// The hash of an exercise's uploaded picture (customEx media), or of its small poster (the picture itself when it
  /// has none): what `GymStore.uploadedMedia` fetches.
  public static func pictureHash(_ ex: JSON?, poster: Bool = false) -> String? {
    let m = ex?["media"]
    return (poster ? m?["poster"]?["hash"]?.string : nil) ?? m?["hash"]?.string
  }

  static func fold(_ s: String) -> String { s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .init(identifier: "en")) }
  static func words(_ s: String) -> [String] { fold(s).split { !$0.isLetter && !$0.isNumber }.map(String.init) }

  /// Every word typed must begin a word of the name, body part, equipment or target; names that start with the query
  /// come first, then names holding every word, then the rest (by name).
  /// ponytail: no typo tolerance (the web's searchExercises ranks with edit distance over the vocabulary); add it when
  /// a misspelt search coming up empty is reported.
  public static func search(_ list: [Obj], _ query: String, bodyPart: String? = nil) -> [Obj] {
    let pool = bodyPart.map { bp in list.filter { $0["bp"] == .string(bp) } } ?? list
    let q = words(query)
    guard !q.isEmpty else { return pool }
    let scored: [(Obj, Int, String)] = pool.compactMap { e in
      let name = JS.string(e["n"])
      let nameWords = words(name)
      let more = ["bp", "eq", "tg", "mg"].flatMap { words(JS.string(e[$0])) }
      guard q.allSatisfy({ t in (nameWords + more).contains { $0.hasPrefix(t) } }) else { return nil }
      let folded = fold(name)
      let rank = folded.hasPrefix(q.joined(separator: " ")) ? 0 : q.allSatisfy({ t in nameWords.contains { $0.hasPrefix(t) } }) ? 1 : 2
      return (e, rank, folded)
    }
    return scored.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.2 < $1.2 }.map(\.0)
  }

  public static func bodyParts(_ list: [Obj]) -> [String] { Array(Set(list.compactMap { $0["bp"]?.string }.filter { !$0.isEmpty })).sorted() }

  public struct Visit: Equatable, Sendable {
    public let d: String, name: String, sets: [String], top: Double, est: Double?
  }

  /// One exercise's sessions, newest first: the work sets done (as setLabel writes them), the top weight, the best
  /// estimated 1RM.
  public static func history(_ S: JSON?, _ exId: JSON?) -> [Visit] {
    let speed = Labels.speedUnitOf(S)
    var out: [Visit] = []
    for w in JS.arrayOf(S["workouts"]).reversed() {
      for e in History.entriesForExercise(w, exId) {
        let done = JS.arrayOf(e["sets"]).filter { WorkoutModel.hasCompletedWork($0) && !WorkoutModel.isWarmupRow($0) }
        guard !done.isEmpty else { continue }
        let cfg: JSON = { var c = JS.objectOf(e["target"]); c["id"] = e["id"]; return .object(c) }()
        out.append(Visit(d: JS.string(w["d"]), name: JS.string(w["name"]), sets: done.map { Labels.setLabel(e["id"], $0, cfg, speedUnit: speed) },
                           top: History.bestWeightForEntry(e), est: Session.bestSetOf(e, Session.formulaOf(S)).map { JS.number($0["est"]) }))
      }
    }
    return out
  }
}

/// The Stats screen's numbers.
public enum Stats {
  public struct Week: Equatable, Sendable { public let start: String; public let workouts: Int; public let volume: Double; public let minutes: Double }

  /// The last `count` weeks up to the one holding `iso`, oldest first, each starting on the profile's first day.
  public static func weeks(_ S: JSON?, _ iso: String, count: Int) -> [Week] {
    guard let today = Dates.noon(iso) else { return [] }
    let cal = Dates.calendar
    let first = Plan.order(S).first ?? 1
    let back = (cal.component(.weekday, from: today) - 1 - first + 7) % 7
    guard let thisWeek = cal.date(byAdding: .day, value: -back, to: today) else { return [] }
    let starts = (0..<count).reversed().compactMap { cal.date(byAdding: .day, value: -7 * $0, to: thisWeek) }.map(Dates.isoOf)
    var sums = Dictionary(uniqueKeysWithValues: starts.map { ($0, (0, 0.0, 0.0)) })
    for w in JS.arrayOf(S["workouts"]) {
      guard let day = History.workoutDay(w), let start = starts.last(where: { $0 <= day }),
            let end = Dates.noon(start).flatMap({ cal.date(byAdding: .day, value: 7, to: $0) }).map(Dates.isoOf), day < end else { continue }
      sums[start]!.0 += 1
      sums[start]!.1 += History.workoutVolume(w)
      sums[start]!.2 += History.workoutDuration(w) / 60000
    }
    return starts.map { Week(start: $0, workouts: sums[$0]!.0, volume: sums[$0]!.1, minutes: sums[$0]!.2) }
  }

  /// The exercises trained in the most workouts, for the strength charts.
  public static func topExercises(_ S: JSON?, limit: Int) -> [JSON] {
    var count: [String: (Int, JSON)] = [:]
    for w in JS.arrayOf(S["workouts"]) {
      for id in Set(JS.arrayOf(w["entries"]).compactMap { e -> String? in JS.isNullish(e["id"]) ? nil : JS.string(e["id"]) }) {
        let e = JS.arrayOf(w["entries"]).first { JS.string($0["id"]) == id }!
        count[id, default: (0, e["id"]!)].0 += 1
      }
    }
    return count.sorted { $0.value.0 != $1.value.0 ? $0.value.0 > $1.value.0 : $0.key < $1.key }.prefix(limit).map(\.value.1)
  }

  /// Volume in thousands of the profile's own unit: tonnes for kg, thousands of pounds for lb (1000 lb is not a
  /// tonne). The Stats card, its chart and Home's last-session line all use this.
  public static func volumeScale(_ unit: String) -> (divisor: Double, label: String) { (1000, unit == "lb" ? "k lb" : "t") }
  public static func volumeText(_ v: Double, unit: String) -> String {
    let s = volumeScale(unit); return "\(Labels.num(.num(v / s.divisor))) \(s.label)"
  }

  /// Weigh-ins, oldest first: (day, weight).
  public static func bodyweight(_ S: JSON?) -> [(d: String, w: Double)] {
    JS.arrayOf(S["bodyweight"]).compactMap { e in
      guard let d = e["d"]?.string, JS.number(e["w"]) > 0 else { return nil }
      return (d, JS.number(e["w"]))
    }.sorted { $0.d < $1.d }
  }

  /// A weigh-in as the web writes one (sheets.jsx): one a day, with when it was entered.
  public static func weighInOp(_ iso: String, _ w: Double, now: Double) -> JSON {
    Sync.upsertOp("bodyweight", .object(["d": .string(iso), "w": .num(w), "t": .num(now)]))
  }
}

/// The Plan screen: the week and the routines.
public enum Plan {
  /// Weekdays in the profile's order: Monday first unless it chose Sunday (format.js weekOrder; 0 = Sunday).
  public static func order(_ S: JSON?) -> [Int] {
    let first = Dates.weekStartOf(S)
    return (0..<7).map { (first + $0) % 7 }
  }

  /// The routines on a weekday, routines deleted since left out (a single id is how older plans stored one).
  public static func routineIds(_ S: JSON?, _ wd: Int) -> [JSON] {
    let raw = S["week"][String(wd)]
    let ids: [JSON] = JS.isNullish(raw) ? [] : (raw!.array ?? [raw!])
    let known = Set(JS.arrayOf(S["routines"]).compactMap { $0["id"] })
    return ids.filter(known.contains)
  }

  /// A weekday's routines, written as the web writes them (a list; no key for a rest day).
  public static func setDayOps(_ wd: Int, _ ids: [JSON]) -> [JSON] {
    [Sync.setKeyOp("week", String(wd), ids.isEmpty ? nil : .array(ids))]
  }

  /// A routine deleted, and every weekday and date override pointing at it (routines.js deleteRoutine).
  public static func deleteRoutineOps(_ S: JSON?, _ id: String) -> [JSON] {
    var ops = [Sync.removeOp("routines", id)]
    for (d, v) in JS.objectOf(S["week"]) {
      let ids: [JSON] = v.array ?? [v]
      guard ids.contains(.string(id)) else { continue }
      let next = ids.filter { $0 != .string(id) }
      ops.append(Sync.setKeyOp("week", d, next.isEmpty ? nil : .array(next)))
    }
    for (iso, v) in JS.objectOf(S["dayPlan"]) where v == .string(id) { ops.append(Sync.setKeyOp("dayPlan", iso, nil)) }
    return ops
  }

  /// A new id, as the web's uid() makes one (time in base 36 and five random characters).
  public static func uid(now: Date = Date()) -> String {
    String(Int64(now.timeIntervalSince1970 * 1000), radix: 36) + String((0..<5).map { _ in "0123456789abcdefghijklmnopqrstuvwxyz".randomElement()! })
  }
}

/// The routine editor's copy: the routine as it was when editing began, and the edits.
public struct RoutineDraft: Equatable, Sendable {
  public let base: Obj?
  public var draft: Obj
  public init(base: Obj?, id: String) { self.base = base; draft = base ?? ["id": .string(id)] }
  /// What Save sends: a new routine added, or only the fields edited (Sync.routineSaveOp).
  public var saveOp: JSON { Sync.routineSaveOp(original: base.map(JSON.object), edited: .object(draft)) }
}
