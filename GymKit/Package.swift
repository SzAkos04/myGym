// swift-tools-version: 6.0
// myGym's logic without the iPhone: the state document, progression, sync. `swift test` here runs on
// the Mac in seconds; the app (MyGym.xcodeproj) compiles these same sources into itself.
import PackageDescription

let package = Package(
  name: "GymKit",
  platforms: [.iOS(.v17), .macOS(.v14)],
  products: [.library(name: "GymKit", targets: ["GymKit"])],
  targets: [
    .target(name: "GymKit", resources: [.copy("Resources")]),
    .testTarget(name: "GymKitTests", dependencies: ["GymKit"], resources: [.copy("Fixtures"), .copy("Parity")])
  ]
)
