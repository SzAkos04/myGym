import Foundation
import Observation
import UIKit

/// The app's state: the profile's document, the running session in it, the rest timer. Every change goes
/// through GymKit (Live, Session) and is saved right away, off the main thread and in order, so a set ticked
/// is on disk before the phone goes back in the bag. Demo mode runs on the web's demo profile and saves nothing.
@MainActor @Observable
final class GymStore {
  private(set) var doc: GymDocument
  private let file: DocumentFile?
  private let saveQueue = DispatchQueue(label: "mygym.save")
  let demo: Bool

  /// The rest running after a set: when it ends and how long it was.
  struct Rest: Equatable { var ends: Date; var total: Double }
  var rest: Rest?
  /// What the last finish found, for the summary sheet.
  var summary: Live.Finished?
  /// Whether a ticked set starts the rest timer. Off until switched on (the workout's ⋯ menu); a setting of this
  /// phone, not of the profile, so it stays out of the document the web app shares. Demo mode keeps it in memory.
  var autoRest: Bool {
    didSet {
      if !autoRest { rest = nil }
      if !demo { UserDefaults.standard.set(autoRest, forKey: Self.autoRestKey) }
    }
  }
  static let autoRestKey = "autoRest"

  // MARK: sync state (GymStore+Sync.swift); none in demo mode
  /// The folder the document lives in (nil in demo mode): the connection file and the operation log sit beside it.
  let dir: URL?
  /// The server this phone is paired with, and whose profile it is.
  var connection: Connection?
  struct Connection: Codable, Equatable { var server: String; var account: String }
  enum SyncState: Equatable { case idle, syncing, offline(String), signedOut }
  var syncState: SyncState = .idle
  var lastSynced: Date?
  /// Workouts saved here and not on the server yet.
  var waiting = 0
  /// A first pairing that found workouts only on this phone: upload them, or leave them out (PairingSheet asks).
  var pendingUpload: [JSON]?
  var pendingServer: Obj?
  @ObservationIgnored var syncing = false
  @ObservationIgnored var syncAgain = false
  @ObservationIgnored var renewed = false

  init(launch: Launch) {
    demo = launch.demo
    dir = launch.demo ? nil : launch.dataDir.map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    autoRest = !launch.demo && UserDefaults.standard.bool(forKey: Self.autoRestKey)
    let demoDoc = { Bundle.main.url(forResource: "demo-state", withExtension: "json").flatMap { try? GymDocument(data: Data(contentsOf: $0)) } ?? GymDocument() }
    if demo {
      doc = demoDoc()
      file = nil
    } else {
      let dir = launch.dataDir.map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      let f = DocumentFile(url: dir.appendingPathComponent("state.json"))
      file = f
      let loaded = (try? f.load()) ?? GymDocument()
      if launch.seedDemo && loaded.raw.isEmpty {
        doc = demoDoc()
        try? f.save(doc)
      } else {
        doc = loaded
      }
    }
    Catalog.shared.registerCustom(doc.raw["customEx"])
    loadConnection()
  }

  var S: JSON { .object(doc.raw) }
  var active: Obj? { doc.raw["active"]?.object }
  var routines: [JSON] { doc.routines }
  var restSec: Double { doc.restSec }

  func commit(_ raw: [String: JSON]) {
    doc.raw = raw
    guard let file else { return }
    let snapshot = doc
    saveQueue.async { try? file.save(snapshot) }
  }

  /// Waits for the saves already queued (the app is going to the background).
  func flush() { saveQueue.sync {} }

  private func setActive(_ a: Obj?) {
    var raw = doc.raw
    raw["active"] = a.map(JSON.object) ?? .null
    commit(raw)
  }

  // MARK: the session

  func start(_ routineIds: [JSON]) {
    guard active == nil else { return }
    let now = Date()
    setActive(Live.begin(S, routineIds: routineIds, bw: nil, now: now.timeIntervalSince1970 * 1000,
                         id: String(Int64(now.timeIntervalSince1970 * 1000), radix: 36) + String(Int.random(in: 1000...9999), radix: 36),
                         today: Dates.isoOf(now)))
    rest = nil
  }

  func discard() { setActive(nil); rest = nil }

  func setField(_ idx: Int, _ i: Int, _ field: String, _ v: Double?) {
    guard let a = active else { return }
    setActive(Live.setField(a, idx, i, field, v.map(JSON.num)))
  }

  func setSideField(_ idx: Int, _ i: Int, _ side: String, _ field: String, _ v: Double?) {
    guard let a = active else { return }
    setActive(Live.setSideField(a, idx, i, side, field, v.map(JSON.num) ?? .null))
  }

  func addSet(_ idx: Int) { if let a = active { setActive(Live.addSet(a, idx)) } }
  func addWarmup(_ idx: Int) { if let a = active { setActive(Live.addWarmup(S, a, idx)) } }
  /// false when it is the exercise's last set (one always stays).
  @discardableResult func removeSet(_ idx: Int, _ i: Int) -> Bool {
    guard let a = active, let next = Live.removeSetAt(a, idx, i) else { return false }
    setActive(next)
    return true
  }

  /// A set ticked: saved with when it happened, then the rest it earned (none after the workout's last set,
  /// none in the middle of a superset round, none before a warm-up).
  func toggle(_ idx: Int, _ i: Int, side: String? = nil) {
    guard let a = active else { return }
    let t = Live.toggle(a, idx, i, side: side, now: Date().timeIntervalSince1970 * 1000)
    setActive(t.active)
    guard t.checked else { return }
    // A tap for a set; the "success" buzz when an exercise (or the whole session) is complete.
    if t.exerciseDone || t.workoutDone { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    else { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    if t.workoutDone || !autoRest { rest = nil; return }
    let entries = JS.arrayOf(t.active["entries"])
    let units = History.supersetUnits(entries)
    let unit = units.first { $0.contains(idx) } ?? [idx]
    let unitDone = unit.allSatisfy { ui in JS.arrayOf(entries[ui]["sets"]).allSatisfy { JS.truthy($0["done"]) } }
    if unit.count > 1, let step = Session.supersetFlowStep(entries, unit, idx), !step.unitDone, !step.roundDone { return }
    let next = unitDone ? Session.nextUnfinishedUnit(entries, units, idx) : nil
    if let next, next.contains(where: { ui in JS.arrayOf(entries[ui]["sets"]).contains { WorkoutModel.isWarmupRow($0) && !JS.truthy($0["done"]) } }) { rest = nil; return }
    let pyramidRest = Pyramid.pyramidRestFor(entries[idx]["target"], JS.arrayOf(entries[idx]["sets"]), i)
    let sec = Session.restSecFor(entries, unit, restSec, setRest: (idx, pyramidRest))
    let after = Session.warmupRestSecFor(entries[idx], i, sec)
    guard after > 0, Session.restAfterSet(unitDone: unitDone, lastUnit: next == nil && unitDone) else { rest = nil; return }
    rest = Rest(ends: Date().addingTimeInterval(after), total: after)
  }

  func skipRest() { rest = nil }
  func addRest(_ sec: Double) { if let r = rest { rest = Rest(ends: r.ends.addingTimeInterval(sec), total: r.total + sec) } }

  /// What to do with the sets still open when the session is saved.
  enum FinishMode { case asIs, tickAll, dropUnfinished }

  /// Finish and save: records, the workout appended, the confirmed weights raised, the session closed.
  func finish(_ mode: FinishMode = .asIs) {
    var raw = doc.raw
    if let a = active {
      switch mode {
      case .asIs: break
      case .tickAll: raw["active"] = .object(Live.markAllSetsDone(a))
      case .dropUnfinished: raw["active"] = .object(Live.dropUnfinished(a))
      }
    }
    guard let f = Live.finish(raw, now: Date().timeIntervalSince1970 * 1000) else { return }
    let before = JS.objectOf(doc.raw["exWeights"])
    commit(f.state)
    rest = nil
    summary = f
    // Paired: the workout goes to the server as an operation (and stays here meanwhile), right away when it can.
    if connection != nil {
      queue(Sync.finishedOp(workout: f.workout, exWeightsBefore: before, exWeightsAfter: JS.objectOf(f.state["exWeights"])))
      Task { await syncNow() }
    }
  }

  // MARK: the whole profile

  /// Replaces the profile with a backup's (the web's JSON export). Throws when the file is not one.
  func importBackup(_ data: Data) throws {
    let next = try Backup.read(data)
    Catalog.shared.registerCustom(next.raw["customEx"])
    rest = nil
    commit(next.raw)
  }

  /// The web's demo profile, to try the app with.
  func loadDemo() {
    guard let url = Bundle.main.url(forResource: "demo-state", withExtension: "json"), let data = try? Data(contentsOf: url) else { return }
    try? importBackup(data)
  }

  // MARK: reading

  /// What each exercise of a routine is set to next time: "60 kg · 3 × 8".
  func nextLine(_ cfg: JSON, routine: JSON) -> String {
    let built = Session.buildPlannedEntry(S, cfg, routine)
    let t = built["target"]
    let mode = History.modeOf(cfg)
    let unit = doc.unit
    if mode == "cardio" { return "\(Today.num(JS.number(t["min"] ?? .number(20)))) min" }
    let sets = Today.num(JS.number(t["sets"] ?? .number(1)))
    if mode == "time" { return "\(sets) × \(History.fmtSec(t["sec"]))" }
    let w = JS.number(t["weight"])
    let load = w > 0 ? "\(Today.num(w)) \(unit) · " : ""
    return "\(load)\(sets) × \(Today.num(JS.number(t["reps"])))"
  }
}
