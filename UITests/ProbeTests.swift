import XCTest

/// Asserts nothing: it tells what happened, line by line, after "PROBE".
@MainActor final class ProbeTests: XCTestCase {
  private func launch(_ mode: String) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = [mode]
    app.launch()
    sleep(2)
    return app
  }

  private func log(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["log"].firstMatch }

  private func tell(_ app: XCUIApplication, _ what: String) {
    sleep(2)
    let all = log(app).label.split(separator: "\n").map(String.init)
    let moves = all.filter { $0.contains(" y ") }
    print("PROBE == \(what)")
    for l in all where !l.contains(" y ") { print("PROBE    \(l)") }
    print("PROBE    \(moves.count) moves, first \(moves.prefix(3)), last \(moves.suffix(8))")
    // The largest steps between two moves once the finger is gone.
    let free = moves.filter { !$0.hasSuffix(" t") }.compactMap { l -> (Double, Double)? in
      let p = l.split(separator: " ")
      guard p.count >= 3, let t = Double(p[0]), let y = Double(p[2]) else { return nil }
      return (t, y)
    }
    let steps = zip(free, free.dropFirst()).map { a, b in (abs(b.1 - a.1), Int(b.0 - a.0), Int(a.1)) }
    let largest = steps.sorted { $0.0 > $1.0 }.prefix(4).map { "\(Int($0.0)) pt in \($0.1) ms at \($0.2)" }
    print("PROBE    largest steps after the finger: \(largest)")
    log(app).tap()
  }

  /// By so many points, at so many points per second; held at the end, or let go in full speed.
  private func drag(
    _ app: XCUIApplication, from: Double, by: Double, speed: Double, hold: Double, x: Double = 0.5, dx: Double = 0
  ) {
    let a = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: from))
    a.press(
      forDuration: 0.02, thenDragTo: a.withOffset(CGVector(dx: dx, dy: by)),
      withVelocity: XCUIGestureVelocity(rawValue: CGFloat(speed)), thenHoldForDuration: hold)
  }

  private func upAndDown(_ mode: String) {
    let app = launch(mode)
    tell(app, "\(mode): at the start")
    drag(app, from: 0.6, by: -20, speed: 200, hold: 0.4)
    tell(app, "\(mode): a little up and let go (expected 0)")
    drag(app, from: 0.6, by: -120, speed: 300, hold: 0.4)
    tell(app, "\(mode): slowly up by 120 (expected 230)")
    drag(app, from: 0.7, by: -150, speed: 1500, hold: 0)
    tell(app, "\(mode): from the stop flung up (expected free, beyond 380)")
    drag(app, from: 0.5, by: 250, speed: 3500, hold: 0)
    tell(app, "\(mode): from below flung back (expected 230)")
    drag(app, from: 0.4, by: 120, speed: 1500, hold: 0)
    tell(app, "\(mode): from the stop flung down (expected 0)")
    drag(app, from: 0.7, by: -200, speed: 2500, hold: 0)
    tell(app, "\(mode): from the picture flung up (expected 230)")
    drag(app, from: 0.6, by: 0, speed: 1200, hold: 0, x: 0.85, dx: -300)
    sleep(1)
    let field = app.textFields.allElementsBoundByIndex.map { "\($0.frame)" }
    tell(app, "\(mode): after a swipe sideways that began on the list; fields at \(field)")
  }

  func testBehavior() { upAndDown("behavior") }
  func testProxy() { upAndDown("proxy") }
  func testOwn() { upAndDown("own") }

  func testOutside() {
    let app = launch("outside")
    drag(app, from: 0.7, by: -150, speed: 800, hold: 0)
    tell(app, "outside: a pan of ours sets the position, a spring brings it to 230, rows change on the way")
  }

  func testKeyboard() {
    let app = launch("behavior")
    drag(app, from: 0.7, by: -200, speed: 2500, hold: 0)
    sleep(2)
    let f = app.textFields["field"].firstMatch
    print("PROBE == keyboard: field at \(f.frame)")
    f.tap()
    sleep(2)
    let k = app.keyboards.firstMatch
    print("PROBE    field now \(f.frame), keyboard \(k.exists ? "\(k.frame)" : "none")")
    tell(app, "keyboard")
  }
}
