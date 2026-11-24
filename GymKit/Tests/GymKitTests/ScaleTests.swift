import Foundation
import Testing
@testable import GymKit

/// A three-year profile (~540 workouts, about 1 MB, docs/dev/SYNC_SPEED.md in myGym) is read on every launch and
/// written after every set. Bounds are for a Debug build on a Mac; the iPhone 11 is a few times slower.
@Suite struct ScaleTests {
  @Test func threeYearsReadAndWrittenQuickly() throws {
    var doc = try GymDocument(data: DocumentTests.fixture("demo-state"))
    let ws = doc.workouts
    doc.raw["workouts"] = .array((0..<540).map { ws[$0 % ws.count] })
    let data = doc.data()
    #expect(data.count > 500_000)

    let clock = ContinuousClock()
    var back = GymDocument()
    let read = try clock.measure { back = try GymDocument(data: data) }
    let write = clock.measure { _ = back.data() }
    print("ScaleTests \(data.count / 1024) KB: read \(read), write \(write)")
    #expect(back == doc)
    #expect(read < .milliseconds(150))
    #expect(write < .milliseconds(150))
  }
}
