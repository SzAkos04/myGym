import Foundation
import Testing
@testable import GymKit

/// Training on the web and on the phone in turn: what the web saved is on the phone at the next open (the app runs
/// `syncNow` each time it comes to the foreground), and Home says whether the phone reaches the server.
@MainActor @Suite struct ServerStatusTests {
  typealias S = ScriptedServer

  @Test func aWorkoutTheWebSavedIsHereAtTheNextOpen() async throws {
    let w = World()
    w.server.setDoc(S.A, StoreSyncTests.doc(rev: 3))
    let s = try await w.paired(S.A)
    #expect(s.doc.workouts.isEmpty)
    w.server.setDoc(S.A, StoreSyncTests.doc(rev: 4, ["workouts": .array([DemoData.workout("web1")])]))
    await s.syncNow()
    #expect(StoreSyncTests.keys(s.doc.raw) == StoreSyncTests.keys(w.server.doc(S.A)) && s.doc.workouts.count == 1)
  }

  @Test func notPairedAndDemoSayNothingAboutAServer() {
    #expect(World().open().serverStatus == .notPaired)
    var d = World(); d.demo = true
    #expect(d.open().serverStatus == .demo)
  }

  @Test func theStatusFollowsWhatTheServerLastAnswered() async throws {
    let w = World()
    w.server.setDoc(S.A, StoreSyncTests.doc(rev: 3))
    let s = try await w.paired(S.A)
    guard case .connected(let at?) = s.serverStatus else { Issue.record("connected after pairing: \(s.serverStatus)"); return }
    #expect(abs(at.timeIntervalSinceNow) < 5)

    let gate = w.server.hold("GET /api/data/rev")
    let t = Task { await s.syncNow() }
    #expect(await gate.reached())
    #expect(s.serverStatus == .syncing)
    gate.open(); await t.value
    if case .connected = s.serverStatus {} else { Issue.record("connected again: \(s.serverStatus)") }

    w.server.down = true
    await s.syncNow()
    guard case .offline = s.serverStatus else { Issue.record("offline while down: \(s.serverStatus)"); return }
    w.server.down = false
    await s.syncNow()
    if case .connected = s.serverStatus {} else { Issue.record("connected once it answers: \(s.serverStatus)") }

    w.server.answer("GET /api/data/rev", status: 401, body: #"{"error":"not signed in"}"#)
    await s.syncNow()
    #expect(s.serverStatus == .signedOut)
  }
}
