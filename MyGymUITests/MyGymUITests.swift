import XCTest

/// The real app, tapped through in demo mode (fake data, no server). Catches what unit tests can't: a screen
/// that crashes, a tab that goes nowhere, text that can't be read.
final class MyGymUITests: XCTestCase {
  var app: XCUIApplication!
  static let tabs = ["Home", "Plan", "Workout", "Stats", "Exercises"]

  override func setUp() {
    continueAfterFailure = false
    app = XCUIApplication()
    app.launchEnvironment["MYGYM_DEMO"] = "1"
    app.launch()
  }

  private func tab(_ name: String) { app.tabBars.buttons[name].firstMatch.tap() }
  private func shows(_ e: XCUIElement) -> Bool { e.exists || e.waitForExistence(timeout: 3) }

  func testEveryTabOpens() {
    for name in Self.tabs {
      tab(name)
      XCTAssertTrue(shows(app.descendants(matching: .any)["screen.\(name.lowercased())"].firstMatch), name)
    }
  }

  /// Text must stand out from its background in light and dark mode alike. iOS's own audit measures it on every tab.
  func testContrastInLightAndDarkMode() throws {
    addTeardownBlock { XCUIDevice.shared.appearance = .light }  // the simulator keeps it
    var found: [String] = []
    for mode in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = mode
      for name in Self.tabs {
        tab(name)
        try app.performAccessibilityAudit(for: .contrast) { issue in
          // Not ours: iOS's own secondary greys ("nearly passed") and disabled controls.
          if !(issue.compactDescription.contains("nearly") || issue.element?.isEnabled == false) {
            found.append("\(mode == .dark ? "dark" : "light") · \(name): \(issue.element?.label ?? "?") \(issue.element.map { "\($0.elementType.rawValue) \($0.frame)" } ?? "") – \(issue.compactDescription)")
          }
          return true
        }
      }
    }
    XCTAssertEqual(found, [], found.joined(separator: "\n"))
  }
}
