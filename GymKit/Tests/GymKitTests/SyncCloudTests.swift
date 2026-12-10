import Foundation
import Testing
@testable import GymKit

/// The cloud's states (the web's sync-cloud.js table), from synthetic store states: no server is contacted.
@Suite struct SyncCloudTests {
  static let t = Date(timeIntervalSince1970: 1_800_000_000)
  static func of(demo: Bool = false, paired: Bool = true, shown: Bool = true, _ state: GymStore.SyncState = .idle,
                 waiting: Int = 0, last: Date? = t, busy: Bool = false, waited: Bool = false) -> SyncCloud? {
    SyncCloud.of(demo: demo, paired: paired, shown: shown, state: state, waiting: waiting, lastSynced: last, busy: busy, pendingWaited: waited)
  }

  @Test func eachStateTheStoreCanTellApart() {
    #expect(Self.of() == .ok(Self.t) && Self.of()?.line == "All synced")
    #expect(Self.of(last: nil) == .never && Self.of(last: nil)?.line == "Not synced yet", "never synced is not success")
    #expect(Self.of(.syncing, busy: true) == .syncing)
    #expect(Self.of(.syncing, busy: false) == .ok(Self.t), "a sync under ~300 ms does not turn the arrows")
    #expect(Self.of(waiting: 3, waited: true) == .waiting(3) && Self.of(waiting: 3, waited: true)?.line == "3 changes waiting")
    #expect(Self.of(waiting: 3, waited: false) == .ok(Self.t), "a change in its grace is not news")
    #expect(Self.of(.offline("No connection"), busy: true) == .offline("No connection"), "a retry over a dead server stays crossed out")
    #expect(Self.of(.signedOut) == .signedOut && Self.of(.signedOut)!.trouble && !Self.of()!.trouble)
  }

  @Test func nothingToWatchShowsNoCloud() {
    #expect(Self.of(demo: true) == nil && Self.of(paired: false) == nil && Self.of(shown: false) == nil)
  }

  @Test func everyStateHasItsOwnShape() {
    let all: [SyncCloud] = [.ok(Self.t), .never, .syncing, .waiting(1), .offline(""), .signedOut]
    #expect(Set(all.map(\.symbol)).count == all.count && Set(all.map(\.line)).count == all.count)
  }
}
