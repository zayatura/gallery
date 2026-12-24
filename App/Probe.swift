import SwiftUI
import UIKit

/// Where the page may rest: at the picture (0), at its stop, or anywhere further.
enum Rules {
  static let stop = 230.0, begin = 520.0, fast = 700.0, near = 30.0
  /// Nil: wherever it was going.
  static func rest(_ at: Double, _ speed: Double, _ end: Double) -> Double? {
    if at >= stop { return end >= stop ? nil : stop }
    if abs(speed) > fast { return speed > 0 ? stop : 0 }
    return at < near ? 0 : stop
  }
}

@MainActor final class Log {
  static let shared = Log()
  private(set) var lines: [String] = []
  let view = UILabel()
  func add(_ s: String) {
    lines.append(s)
    view.accessibilityLabel = lines.joined(separator: "\n")
  }
  func clear() {
    lines = []
    view.accessibilityLabel = "-"
  }
}

struct Stops: ScrollTargetBehavior {
  func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
    let from = context.originalTarget.rect.minY, to = target.rect.minY, v = context.velocity.dy
    let rest = Rules.rest(Double(from), Double(v), Double(to))
    if let rest { target.rect.origin.y = CGFloat(rest) }
    let line =
      "behavior from \(Int(from)) to \(Int(to)) v \(Int(v)) rest \(rest.map { "\(Int($0))" } ?? "free") container \(Int(context.containerSize.height)) content \(Int(context.contentSize.height))"
    MainActor.assumeIsolated { Log.shared.add(line) }
  }
}

@MainActor @Observable final class Facts {
  var rows = 30
  var text = ""
}

struct Details: View {
  @Bindable var facts: Facts
  let usesBehavior: Bool
  var body: some View {
    if usesBehavior { list.scrollTargetBehavior(Stops()) } else { list }
  }
  private var list: some View {
    List {
      Section { TextField("field", text: $facts.text).accessibilityIdentifier("field") }
      Section("more") { ForEach(0..<facts.rows, id: \.self) { Text("row \($0)") } }
    }
    .scrollContentBackground(.hidden)
    .contentMargins(.top, Rules.begin, for: .scrollContent)
    .ignoresSafeArea(.container, edges: .vertical)
  }
}

/// The scroll view's delegate is SwiftUI's own; this one passes everything on, and only bends where it stops.
final class Proxy: NSObject, UICollectionViewDelegate {
  nonisolated(unsafe) let real: (any UIScrollViewDelegate)?
  init(_ real: (any UIScrollViewDelegate)?) { self.real = real }
  override func responds(to s: Selector!) -> Bool { super.responds(to: s) || (real?.responds(to: s) ?? false) }
  override func forwardingTarget(for s: Selector!) -> Any? { real }
  func scrollViewWillEndDragging(
    _ s: UIScrollView, withVelocity v: CGPoint, targetContentOffset t: UnsafeMutablePointer<CGPoint>
  ) {
    real?.scrollViewWillEndDragging?(s, withVelocity: v, targetContentOffset: t)
    let top = Double(s.adjustedContentInset.top), from = Double(s.contentOffset.y) + top, to = Double(t.pointee.y) + top
    let rest = Rules.rest(from, Double(v.y) * 1000, to)
    if let rest { t.pointee.y = CGFloat(rest - top) }
    Log.shared.add("proxy from \(Int(from)) to \(Int(to)) v \(Int(v.y * 1000)) rest \(rest.map { "\(Int($0))" } ?? "free")")
  }
}

final class ProbeController: UIViewController {
  let facts = Facts()
  let pager = UIScrollView(), picture = UIView()
  var hosts: [UIHostingController<Details>] = []
  var watch: NSKeyValueObservation?
  var proxy: Proxy?
  var began = 0.0
  var link: CADisplayLink?
  let args = ProcessInfo.processInfo.arguments

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .black
    pager.isPagingEnabled = true
    pager.contentInsetAdjustmentBehavior = .never
    pager.accessibilityIdentifier = "pager"
    view.addSubview(pager)
    picture.backgroundColor = .systemTeal
    pager.addSubview(picture)
    for _ in 0..<2 {
      let h = UIHostingController(rootView: Details(facts: facts, usesBehavior: args.contains("behavior")))
      h.view.backgroundColor = .clear
      addChild(h)
      pager.addSubview(h.view)
      h.didMove(toParent: self)
      hosts.append(h)
    }
    let label = Log.shared.view
    label.isAccessibilityElement = true
    label.accessibilityIdentifier = "log"
    label.backgroundColor = .red
    label.isUserInteractionEnabled = true
    label.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(cleared)))
    view.addSubview(label)
    if args.contains("outside") {
      hosts[0].view.isUserInteractionEnabled = false
      view.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(panned)))
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    let b = view.bounds
    pager.frame = b
    pager.contentSize = CGSize(width: b.width * 2, height: b.height)
    for (i, h) in hosts.enumerated() {
      h.view.frame = CGRect(x: b.width * CGFloat(i), y: 0, width: b.width, height: b.height)
    }
    if picture.bounds.isEmpty { picture.frame = CGRect(x: 0, y: 200, width: b.width, height: 344) }
    Log.shared.view.frame = CGRect(x: 0, y: 60, width: 44, height: 44)
  }

  func list(in v: UIView) -> UIScrollView? {
    if let s = v as? UIScrollView { return s }
    for c in v.subviews { if let s = list(in: c) { return s } }
    return nil
  }
  var scroll: UIScrollView? { hosts.first.flatMap { list(in: $0.view) } }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
      guard let s = scroll else { return Log.shared.add("no scroll view") }
      let delegate = s.delegate.map { "\(type(of: $0))" } ?? "none"
      Log.shared.add(
        "iOS \(UIDevice.current.systemVersion) scroll \(type(of: s)) delegate \(delegate) offset \(Int(s.contentOffset.y)) inset \(Int(s.adjustedContentInset.top)) content \(Int(s.contentSize.height)) bounds \(Int(s.bounds.height))"
      )
      if args.contains("proxy") {
        proxy = Proxy(s.delegate)
        s.delegate = proxy
      }
      if args.contains("own") { s.panGestureRecognizer.addTarget(self, action: #selector(listPanned)) }
      began = CACurrentMediaTime()
      watch = s.observe(\.contentOffset, options: [.new]) { [weak self] s, _ in
        MainActor.assumeIsolated { self?.moved(s) }
      }
    }
  }

  private func moved(_ s: UIScrollView) {
    let y = Double(s.contentOffset.y + s.adjustedContentInset.top)
    picture.transform = CGAffineTransform(translationX: 0, y: -y)
    let t = Int((CACurrentMediaTime() - began) * 1000)
    Log.shared.add("\(t) y \((y * 10).rounded() / 10)" + (s.isTracking ? " t" : s.isDecelerating ? " d" : ""))
  }

  @objc func cleared() { Log.shared.clear() }

  var start = 0.0, speed = 0.0, last = 0.0
  @objc func panned(_ r: UIPanGestureRecognizer) {
    guard let s = scroll else { return }
    let top = Double(s.adjustedContentInset.top)
    switch r.state {
    case .began: start = Double(s.contentOffset.y) + top
    case .changed:
      put(max(0, start - Double(r.translation(in: view).y)), s)
      // What the server says comes in the middle of it.
      if Double(s.contentOffset.y) + top > 60, facts.rows == 30 {
        facts.rows = 34
        Log.shared.add("rows change under the finger")
      }
    case .ended, .cancelled:
      speed = -Double(r.velocity(in: view).y)
      last = CACurrentMediaTime()
      Log.shared.add("let go v \(Int(speed))")
      let l = CADisplayLink(target: self, selector: #selector(tick))
      l.add(to: .main, forMode: .common)
      link = l
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
        facts.rows = 40
        Log.shared.add("rows change under the spring")
      }
    default: break
    }
  }

  /// The list's own finger: it scrolls the list itself, and where it is let go our spring takes over if the page may not rest there.
  @objc func listPanned(_ r: UIPanGestureRecognizer) {
    guard let s = scroll else { return }
    switch r.state {
    case .began:
      link?.invalidate()
      link = nil
    case .ended, .cancelled:
      let at = Double(s.contentOffset.y + s.adjustedContentInset.top), v = -Double(r.velocity(in: view).y)
      let rest = Rules.rest(at, v, at + v * 0.4995)
      Log.shared.add("own from \(Int(at)) v \(Int(v)) rest \(rest.map { "\(Int($0))" } ?? "free") decelerating \(s.isDecelerating)")
      guard let rest else { return }
      s.setContentOffset(s.contentOffset, animated: false)
      Log.shared.add("stopped, decelerating \(s.isDecelerating)")
      goal = rest
      speed = v
      last = CACurrentMediaTime()
      let l = CADisplayLink(target: self, selector: #selector(tick))
      l.add(to: .main, forMode: .common)
      link = l
    default: break
    }
  }

  var goal = Rules.stop
  private func put(_ y: Double, _ s: UIScrollView) {
    let top = Double(s.adjustedContentInset.top)
    s.contentOffset.y = CGFloat(y - top)
    let now = Double(s.contentOffset.y) + top
    if abs(now - y) > 0.6 { Log.shared.add("WANTED \(y) GOT \(now)") }
  }

  @objc func tick(_ l: CADisplayLink) {
    guard let s = scroll else { return }
    let now = CACurrentMediaTime(), dt = min(0.04, now - last)
    last = now
    var y = Double(s.contentOffset.y + s.adjustedContentInset.top)
    speed += (320 * (goal - y) - 36 * speed) * dt
    y += speed * dt
    if abs(y - goal) < 0.5, abs(speed) < 10 {
      y = goal
      l.invalidate()
      Log.shared.add("spring at rest")
    }
    put(y, s)
  }
}

@main final class AppDelegate: UIResponder, UIApplicationDelegate {
  var window: UIWindow?
  func application(
    _ a: UIApplication, didFinishLaunchingWithOptions o: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    let w = UIWindow(frame: UIScreen.main.bounds)
    w.rootViewController = ProbeController()
    w.makeKeyAndVisible()
    window = w
    return true
  }
}
