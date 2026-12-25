#if canImport(UIKit)
import CoreAPI
import CoreModel
import Observation
import SwiftUI
import UIDesign
import UIKit

/// What the list of the details leaves free around them.
@MainActor @Observable final class DetailsRoom {
  var top = 0.0
  var bottom = 0.0
  /// Beside a camera. The window's: a page that slides in would have another safe area in each frame.
  var leading = 0.0
  var trailing = 0.0
}

/// How the list lies in its scroll view. Asked for so that a change is told; what is free around the rows may be in either.
struct DetailsExtent: Equatable {
  var above = 0.0
  var content = 0.0
}

func kb(_ s: String) {
  let t = String(format: "%.3f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)) + s
  NSLog("KBLOG %@", t)
  if let f = fopen("/tmp/kblog.txt", "a") {
    fputs(t + "\n", f)
    fclose(f)
  }
}

/// The details of one page. Their list lies over the whole page, with room at the top through which the picture is seen, so that
/// every touch scrolls the page; the ground of the details lies beneath it and goes along.
final class PageDetails: UIView {
  /// A finger on the list.
  enum Touch: Equatable {
    case down
    /// Let go with this speed, above 0 further into the details.
    case up(Double)
  }

  let model: DetailsModel
  let host: UIHostingController<DetailsView>
  let ground = UIHostingController(rootView: DetailsGround())
  /// The list scrolled itself here.
  var onScroll: (Double) -> Void = { _ in }
  var onTouch: (Touch) -> Void = { _ in }
  /// The page is to go here: a field that is written in would be under the keyboard, or that is gone and the details end sooner.
  var onShow: (Double) -> Void = { _ in }

  private let room: DetailsRoom
  private(set) var at = 0.0
  private(set) weak var list: UIScrollView?
  private var watch: NSKeyValueObservation?
  private var isPlacing = false
  /// Something else than the list moves the page, or nothing yet: what the list does by itself is not heard.
  var isTaken = false
  /// Laid out anew, for another window or with other room around its rows, the list moves by itself. That is not heard either, and it is
  /// put back a moment later. So many times it was, and has not been yet.
  private var settling = 0
  private var extent = DetailsExtent()
  /// How high the details themselves are.
  private var rows = 0.0
  /// Lies where the keyboard does, which the system sees to: also turned, and nowhere for a small one that floats on an iPad.
  private let keyboard = UIView()
  /// The keyboard lies over this much of the page.
  private var covered = 0.0
  /// How far down the list the line that is written in was when it was last brought into sight.
  private var line: Double?
  /// Where it stands, while what is read of the photo is still on its way and the list is not that long yet.
  private var wanted: Double?

  var page: DetailsPage {
    didSet { if page != oldValue { fit() } }
  }

  /// Above the first line, where the handle is.
  private static let head = 22.0
  /// The ground goes no further up than this, so that its corners are gone.
  private static let above = Double(Corner.large) + 8

  /// `view` makes the list, with this room, which tells how it lies.
  init(_ model: DetailsModel, _ page: DetailsPage, view: (DetailsModel, DetailsRoom, @escaping (DetailsExtent) -> Void) -> DetailsView) {
    self.model = model
    self.page = page
    let room = DetailsRoom()
    self.room = room
    let told = Told()
    host = UIHostingController(rootView: view(model, room) { told.changed($0) })
    super.init(frame: .zero)
    told.changed = { [weak self] in self?.changed($0) }
    clipsToBounds = true
    for h in [ground, host] as [UIViewController] {
      h.view.backgroundColor = .clear
      addSubview(h.view)
    }
    host.sizingOptions = []
    ground.sizingOptions = []
    // What is free beside the camera is told by `keepClear`. The keyboard is ours too: the picture moves up with the field.
    host.safeAreaRegions = []
    ground.safeAreaRegions = []
    ground.view.isUserInteractionEnabled = false
    fit()
    for n in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidChangeFrameNotification] {
      NotificationCenter.default.addObserver(self, selector: #selector(oldMoves), name: n, object: nil)
    }
    Task { [weak self] in
      var last = ""
      while self != nil {
        try? await Task.sleep(for: .seconds(0.05))
        guard let me = self, me.field != nil else { continue }
        let now = me.state
        if now != last { kb("  . \(now)") }
        last = now
      }
    }
    keyboard.isHidden = true
    keyboard.translatesAutoresizingMaskIntoConstraints = false
    addSubview(keyboard)
    keyboardLayoutGuide.usesBottomSafeArea = false
    NSLayoutConstraint.activate([
      keyboard.topAnchor.constraint(equalTo: keyboardLayoutGuide.topAnchor), keyboard.bottomAnchor.constraint(equalTo: bottomAnchor),
      keyboard.leadingAnchor.constraint(equalTo: leadingAnchor), keyboard.trailingAnchor.constraint(equalTo: trailingAnchor),
    ])
  }

  required init?(coder: NSCoder) { nil }

  /// The list is made before this view can be told anything.
  @MainActor private final class Told { var changed: (DetailsExtent) -> Void = { _ in } }

  /// For another photo, of which nothing is known yet.
  func begin(_ row: ViewerRow?, _ page: DetailsPage) {
    model.show(row)
    rows = 0
    extent = DetailsExtent()
    wanted = nil
    covered = 0
    line = nil
    // Laid out, a list tells where it stands once more: that is no scrolling back to the picture.
    isTaken = true
    self.page = page
    fit()
  }

  func keepClear(leading: CGFloat, trailing: CGFloat) {
    if room.leading != Double(leading) { room.leading = Double(leading) }
    if room.trailing != Double(trailing) { room.trailing = Double(trailing) }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if host.view.frame != bounds {
      settle()
      host.view.frame = bounds
    }
    let size = CGSize(width: bounds.width, height: bounds.height + Self.above)
    if ground.view.bounds.size != size { ground.view.bounds.size = size }
    cover()
    show()
    find()
  }

  private func settle() {
    if Self.isOld { return }
    settling += 1
    Task { [weak self] in
      guard let self else { return }
      update()
      settling -= 1
      if settling == 0, !isBusy { place(wanted ?? at) }
    }
  }

  /// SwiftUI takes in now what it was told, and does not wait for its next turn.
  func update() {
    host.view.setNeedsLayout()
    host.view.layoutIfNeeded()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    fit()
  }

  /// The scroll view SwiftUI makes for the list: there once it was laid out in a window.
  private func find() {
    guard list == nil, window != nil, let s = scrollView(in: host.view) else { return }
    list = s
    s.scrollsToTop = false
    s.panGestureRecognizer.addTarget(self, action: #selector(panned))
    watch = s.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.scrolled() } }
    place(wanted ?? at)
  }

  private func scrollView(in v: UIView) -> UIScrollView? {
    if let s = v as? UIScrollView { return s }
    for c in v.subviews { if let s = scrollView(in: c) { return s } }
    return nil
  }

  /// A finger is on it, or it runs out.
  var isBusy: Bool { list.map { $0.isTracking || $0.isDragging || $0.isDecelerating } ?? false }

  /// The furthest it can be scrolled.
  var most: Double {
    guard let list else { return page.stop }
    let all = list.adjustedContentInset
    return max(page.stop, Double(all.top + list.contentSize.height + all.bottom - list.bounds.height))
  }

  /// Whether the picture is seen there, and not the details.
  func isPicture(_ p: CGPoint) -> Bool { Double(p.y) < page.begin - at }

  /// The page is scrolled this far now.
  func place(_ y: Double) {
    at = y
    show()
    guard let list else {
      wanted = y
      return
    }
    wanted = y > most + 0.5 ? y : nil
    isPlacing = true
    list.contentOffset.y = CGFloat(y) - list.adjustedContentInset.top
    isPlacing = false
  }

  /// The list does not go on by itself. That tells the same place once more, which is no movement of the list's.
  func stop() {
    guard let list, list.isDecelerating || list.isDragging else { return }
    isPlacing = true
    list.setContentOffset(list.contentOffset, animated: false)
    isPlacing = false
  }

  private func scrolled() {
    guard !isPlacing, let list else { return }
    let y = Double(list.contentOffset.y + list.adjustedContentInset.top)
    if isTaken, !list.isTracking { return }
    if settling > 0, !isBusy {
      if abs(y - at) > 0.5 { kb("not heard: \(y) instead of \(at), list \(list.bounds.height) content \(list.contentSize.height)") }
      return
    }
    if !isBusy, abs(y - at) > 0.5 { kb("HEARD without a finger: \(y) instead of \(at), list \(list.bounds.height) content \(list.contentSize.height) wanted \(wanted ?? -1)") }
    // What it does by itself while it is not long enough yet is none of the user's.
    if wanted != nil, !isBusy { return }
    wanted = nil
    // Above the picture there is nothing to scroll to: closing the viewer takes a new pull.
    if y < 0 { place(0) } else { at = y }
    show()
    onScroll(at)
  }

  @objc private func panned(_ r: UIPanGestureRecognizer) {
    switch r.state {
    case .began:
      isTaken = false
      onTouch(.down)
    case .ended, .cancelled, .failed: onTouch(.up(-Double(r.velocity(in: self).y)))
    default: break
    }
  }

  /// The ground stands where the details begin, and what lies over the picture from the start fades in.
  private func show() {
    let top = max(page.begin - at, -Self.above)
    ground.view.center = CGPoint(x: bounds.midX, y: CGFloat(top) + ground.view.bounds.height / 2)
    alpha = CGFloat(min(1, max(0, at / DetailsPage.overlap)))
  }

  private func fit() {
    // A photo of which little is known still reaches its stop.
    let top = page.begin + Self.head, bottom = max(foot, page.window + page.stop - page.begin - Self.head - rows)
    if room.top != top || room.bottom != bottom {
      settle()
      room.top = top
      room.bottom = bottom
    }
    show()
  }

  /// Free below the last row.
  private var foot: Double { max(Double(safeAreaInsets.bottom), covered) + 12 }
  /// Scrolled this far, the last row is at the bottom.
  private var end: Double { max(page.stop, page.begin + Self.head + rows + foot - page.window) }
  /// The same, where it is known.
  var last: Double? { rows > 0 ? end : nil }

  // MARK: the keyboard

  static let isOld = UserDefaults.standard.bool(forKey: "oldKeyboard")
  private var oldFrame: CGRect?
  private var oldHeight = 0.0

  private func number(_ x: Double?) -> String {
    guard let x else { return "-" }
    return String(format: "%.1f", x)
  }

  private var state: String {
    var s = "at " + number(at)
    if let field {
      let r = convert(field.bounds, from: field)
      s += " field " + number(Double(r.minY)) + "-" + number(Double(r.maxY))
    }
    s += " line " + number(lineNow)
    if let list {
      s += " offset " + number(Double(list.contentOffset.y)) + " inset " + number(Double(list.adjustedContentInset.top))
      s += " content " + number(Double(list.contentSize.height)) + " list " + number(Double(list.bounds.height))
    }
    s += " most " + number(most) + " covered " + number(covered) + " guide " + number(Double(keyboard.frame.minY))
    s += " page " + number(Double(bounds.width)) + "x" + number(Double(bounds.height))
    s += " begin " + number(page.begin) + " stop " + number(page.stop) + " window " + number(page.window)
    s += " room " + number(room.top) + "+" + number(room.bottom) + " rows " + number(rows) + " end " + number(end)
    s += " wanted " + number(wanted) + (isTaken ? " taken" : "") + (isBusy ? " busy" : "")
    return s
  }

  @objc private func oldMoves(_ n: Notification) {
    let e = n.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
    if window != nil, field != nil || oldFrame != nil {
      let end = e.map { NSCoder.string(for: $0) } ?? "-", screen = NSCoder.string(for: window!.screen.bounds)
      kb(n.name.rawValue + " end " + end + " screen " + screen + " window " + NSCoder.string(for: window!.bounds) + " page " + NSCoder.string(for: bounds))
    }
    if n.name == UIResponder.keyboardWillHideNotification { oldFrame = nil } else if n.name == UIResponder.keyboardWillChangeFrameNotification { oldFrame = e } else { return }
    if Self.isOld { cover() }
  }

  private func oldCover() -> Double {
    guard let window, let oldFrame, field != nil else { return 0 }
    let wide = window.screen.bounds.width
    return abs(oldFrame.width - wide) < wide * 0.1 ? max(0, Double(bounds.height - convert(oldFrame, from: window.screen.coordinateSpace).minY)) : 0
  }

  private func cover() {
    // One that comes for a field elsewhere, as in a sheet above, is none of this page's.
    let free = Double(keyboard.frame.minY), new: Double = free > 0 && free < Double(bounds.height) && field != nil ? Double(bounds.height) - free : 0
    let over: Double = Self.isOld ? oldCover() : new
    guard over != covered else { return }
    kb("cover \(covered) -> \(over) guide \(new) \(state)")
    covered = over
    fit()
    // Where the device was turned, page and rows have their new places a moment later.
    Task { [weak self] in
      self?.update()
      self?.fitKeyboard()
    }
  }

  /// The field that is written in above the keyboard, or without one the page no further than its details go.
  func fitKeyboard() {
    if covered > 0 { keepFieldInSight() } else if at > end + 0.5 { onShow(end) }
  }

  var isWriting: Bool { field != nil }

  /// What is written in.
  private var field: UIView? {
    func first(_ v: UIView) -> UIView? {
      if v.isFirstResponder { return v }
      for c in v.subviews { if let f = first(c) { return f } }
      return nil
    }
    return first(host.view)
  }

  /// How far down the list the line that is written in ends: of a long text the end of the field may be far below.
  private var lineNow: Double? {
    guard let list, let field else { return nil }
    var line = field.bounds
    if let text = field as? any UITextInput, let end = text.selectedTextRange?.end {
      let caret = text.caretRect(for: end)
      if caret.maxY.isFinite, caret.height > 0 { line = caret }
    }
    return Double(list.convert(line, from: field).maxY + list.adjustedContentInset.top)
  }

  private func keepFieldInSight() {
    if Self.isOld {
      guard let field else { return }
      oldHeight = Double(field.bounds.height)
      var line = field.bounds
      if let text = field as? any UITextInput, let end = text.selectedTextRange?.end {
        let caret = text.caretRect(for: end)
        if caret.maxY.isFinite, caret.height > 0 { line = caret }
      }
      let low = Double(convert(line, from: field).maxY) + 12, under = low - (Double(bounds.height) - max(covered, Double(safeAreaInsets.bottom)))
      kb("old keep under \(under) \(state)")
      if under > 0.5 { onShow(at + under) }
      return
    }
    guard let now = lineNow else { return }
    kb("keep line \(line ?? -1) -> \(now) \(state)")
    line = now
    let y = now + 12 + max(covered, Double(safeAreaInsets.bottom)) - Double(bounds.height)
    if y > at + 0.5 { onShow(y) }
  }

  /// The line went elsewhere in the list: the text grew, or rows above it took their places late. Scrolled away from it, one stays there.
  func followField() {
    if Self.isOld {
      if let field, abs(Double(field.bounds.height) - oldHeight) > 1 { keepFieldInSight() }
      return
    }
    guard let now = lineNow else { return }
    if line.map({ abs(now - $0) > 1 }) != false { keepFieldInSight() }
  }

  private func changed(_ new: DetailsExtent) {
    guard new != extent else { return }
    extent = new
    find()
    if let list {
      // The free room is a part of the content (iOS 26.5), and would be none if it were an inset.
      let isWithin = list.adjustedContentInset.top < 1
      let high = max(0, Double(list.contentSize.height) - (isWithin ? room.top + room.bottom : 0))
      // Heights are rounded: every change of the room would ask for another one.
      if abs(high - rows) > 0.5 { rows = high }
    }
    fit()
    if !isBusy { place(wanted ?? at) }
    followField()
  }
}

/// What the details lie on: the user's page colour, opaque, with a handle at its top.
struct DetailsGround: View {
  var body: some View {
    Color(.systemGroupedBackground)
      .overlay { PageTint() }
      .clipShape(.rect(topLeadingRadius: Corner.large, topTrailingRadius: Corner.large, style: .continuous))
      .overlay(alignment: .top) { Capsule().fill(.tertiary).frame(width: 36, height: 5).padding(.top, 7) }
      .ignoresSafeArea()
      .accessibilityHidden(true)
  }
}

/// Over open details, in place of the viewer's own bars: a dark strip under the status bar, as the details scroll beneath it, and the
/// way back to the picture where the viewer's back button is.
final class DetailsBars: UIView {
  var back: () -> Void = {}
  let strip = UIView()
  let button = UIButton(configuration: .glass())

  init(_ label: String) {
    super.init(frame: .zero)
    strip.backgroundColor = .black.withAlphaComponent(0.6)
    strip.isUserInteractionEnabled = false
    button.configuration?.image = UIImage(
      systemName: "chevron.backward", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .regular))
    button.configuration?.cornerStyle = .capsule
    button.accessibilityLabel = label
    button.showsLargeContentViewer = true
    button.largeContentTitle = label
    button.isPointerInteractionEnabled = true
    button.addAction(UIAction { [weak self] _ in self?.back() }, for: .touchUpInside)
    addSubview(strip)
    addSubview(button)
    show(0)
  }

  required init?(coder: NSCoder) { nil }

  override func point(inside p: CGPoint, with e: UIEvent?) -> Bool { !isHidden && button.frame.contains(p) }

  /// They come once the viewer's own are gone.
  func show(_ openness: Double) {
    alpha = CGFloat(max(0, openness * 2 - 1))
    isHidden = openness <= 0.5
  }
}
#endif
