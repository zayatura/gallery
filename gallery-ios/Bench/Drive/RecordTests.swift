import XCTest

/// Moves to film, for the pull request. Not part of the change.
final class RecordTests: XCTestCase {
  private var app = XCUIApplication()

  private func swipe(from: Double, by y: Double, speed: Double, x: Double = 0) {
    let at = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x < 0 ? 0.85 : x > 0 ? 0.15 : 0.6, dy: from))
    at.press(
      forDuration: 0.02, thenDragTo: at.withOffset(CGVector(dx: x, dy: y)), withVelocity: XCUIGestureVelocity(rawValue: speed),
      thenHoldForDuration: 0)
  }

  private func open(_ photo: Int = 3) {
    app.launchArguments = ["-show", "\(photo)"]
    app.launchWhole()
    XCTAssertTrue(app.buttons["Share"].waitToExist(timeout: 60))
    sleep(2)
  }

  func testPhoto() {
    open(5)
    swipe(from: 0.7, by: -230, speed: 700)
    sleep(1)
    swipe(from: 0.75, by: -300, speed: 800)
    sleep(1)
    swipe(from: 0.5, by: 330, speed: 900)
    sleep(1)
    swipe(from: 0.45, by: 300, speed: 900)
    sleep(2)
  }

  func testSideways() {
    open()
    swipe(from: 0.7, by: -230, speed: 700)
    sleep(2)
    swipe(from: 0.7, by: 0, speed: 900, x: -280)
    sleep(2)
    swipe(from: 0.7, by: 0, speed: 900, x: -280)
    sleep(2)
    swipe(from: 0.92, by: 0, speed: 900, x: 280)
    sleep(2)
  }
}
