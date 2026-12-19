//
//  SidebarController.swift
//  iina
//
//  Created by Hechen Li on 2026-06-02.
//  Copyright © 2026 lhc. All rights reserved.
//

import Cocoa

fileprivate let SideBarAnimationDuration = 0.24


/// Owns the two side panels (left/right), the view controllers that can be embedded in them, and
/// all animation, hit-testing, and resize logic. `MainWindowController` delegates mouse events
/// through `handleMouseDown(_:)` / `handleMouseDragged(_:)` / `handleMouseUp(_:)`.
@preconcurrency
@MainActor
class SidebarController: NSObject {
  /// Side of the window where a sidebar is attached.
  enum Side {
    case leading, trailing
  }

  /// What's currently embedded in a sidebar panel.
  enum ViewType {
    case hidden
    case settings
    case playlist
    case plugins
  }

  /// Holds the view, layout constraints, and animation state for one side's sidebar.
  class Panel {
    let side: Side
    let view: SideBarContainer

    var viewType: ViewType = .hidden
    var isShowing: Bool { viewType != .hidden }

    fileprivate var widthConstraint: NSLayoutConstraint!
    var width: CGFloat {
      get { widthConstraint.constant }
      set { widthConstraint.constant = newValue }
    }

    /// Pins the sidebar to its window edge: for a right-side panel it pins
    /// the right edge, for a left-side panel it pins the left edge.
    var edgeConstraint: NSLayoutConstraint!
    /// The edge offset is a small value (zero under current design) when it's visible.
    var edgeOffsetVisible: CGFloat { 0 }
    /// The edge offset is `-width` when hidden beyond the window frame.
    var edgeOffsetHidden: CGFloat { -width }

    /// A constraint added to the video view during animation for freezing its position.
    var videoWidthConstraintForAnimation: NSLayoutConstraint?

    /// The window couldn't expand to open this panel, so hiding it shouldn't shrink the window.
    var didFallBackToSlideIn = false

    init(side: Side, view: SideBarContainer) {
      self.side = side
      self.view = view
    }

    func saveWidth() {
      let key: Preference.Key = side == .leading ? .leadingSidebarWidth : .trailingSidebarWidth
      Preference.set(Int(width), for: key)
    }
  }

  unowned let mainWindow: MainWindowController
  let prefObserver = Preference.Observer()

  init(mainWindow: MainWindowController) {
    self.mainWindow = mainWindow
    super.init()

    // observe sidebar positions
    prefObserver.addAll(viewControllers.map { $0.leadingPrefKey }) { [unowned self] key in
      guard let vc = viewControllers.first(where: { $0.leadingPrefKey == key }) else { return }
      enqueue { [self] in
        guard let panel = sideBars.first(where: { $0.viewType == vc.sidebarType }),
              panel.side != side(for: vc.sidebarType) else { return }
        hideAllImmediately()
        await showSideBar(viewController: vc, type: vc.sidebarType)
      }
    }

    prefObserver.add(.useLiquidGlassSidebar, runNow: true) { [unowned self] _ in
      sideBars.forEach {
        $0.view.setStyle(Preference.liquidGlass(.sidebar) ? .liquidGlass : .visualEffect)
      }
    }
  }

  lazy var leadingSidebar: Panel = Panel(
    side: .leading,
    view: SideBarContainer(mainWindow: mainWindow, isLeading: true)
  )
  lazy var trailingSidebar: Panel = Panel(
    side: .trailing,
    view: SideBarContainer(mainWindow: mainWindow, isLeading: false)
  )
  var sideBars: [Panel] { [leadingSidebar, trailingSidebar] }

  /// Set while the user is dragging a sidebar's resize handle. Drives cursor change.
  private(set) var resizingSidebarSide: Side?

  // MARK: - Embedded view controllers

  lazy var quickSettingView = QuickSettingViewController(mainWindow: mainWindow)
  lazy var playlistView = PlaylistViewController(mainWindow: mainWindow)
  lazy var pluginView = PluginViewController(mainWindow: mainWindow)

  private func viewController(for viewType: ViewType) -> SidebarViewController? {
    switch viewType {
    case .settings: quickSettingView
    case .playlist: playlistView
    case .plugins: pluginView
    case .hidden: nil
    }
  }

  private var viewControllers: [SidebarViewController] {
    [quickSettingView, playlistView, pluginView]
  }

  // MARK: - Layout setup (called from windowDidLoad)

  func install(in contentView: NSView) {
    contentView.addSubview(trailingSidebar.view)
    contentView.addSubview(leadingSidebar.view)
    for panel in sideBars {
      panel.view.padding(.bottom(panel.edgeOffsetVisible), .top(panel.edgeOffsetVisible))
      panel.widthConstraint = panel.view.widthAnchor.constraint(equalToConstant: 60)
      panel.widthConstraint.isActive = true
      switch panel.side {
      case .leading:
        panel.edgeConstraint = panel.view.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: -60)
      case .trailing:
        panel.edgeConstraint = contentView.trailingAnchor.constraint(equalTo: panel.view.trailingAnchor, constant: -60)
      }
      panel.edgeConstraint.isActive = true
      panel.view.isHidden = true
      if Preference.liquidGlass(.sidebar) {
        panel.view.setStyle(.liquidGlass)
      }
    }
  }

  /// Pin a view between the inner edges of the sidebars, used for the titlebar and osc views.
  func pinBetweenSidebars(_ view: NSView) {
    NSLayoutConstraint.activate([
      view.leadingAnchor.constraint(equalTo: leadingSidebar.view.trailingAnchor),
      view.trailingAnchor.constraint(equalTo: trailingSidebar.view.leadingAnchor),
    ])
  }

  // MARK: - Queries

  func sideBar(for side: Side) -> Panel {
    side == .leading ? leadingSidebar : trailingSidebar
  }

  func isShowing(_ type: ViewType, tab: QuickSettingViewController.TabType? = nil) -> Bool {
    if let tab {
      sideBars.contains { viewController(for: $0.viewType)?.currentTab == tab }
    } else {
      // only return whether sidebar type is showing
      sideBars.contains { $0.viewType == type }
    }
  }

  var isAnyVisible: Bool {
    sideBars.contains { $0.isShowing }
  }

  /// Whether the sidebar should show inside the window.
  var shouldSlideIn: Bool {
    Preference.bool(for: .edgeToEdgeVideo)
  }

  /// Views that should swallow mouse events instead of letting them reach the video area.
  var mouseActionDisabledViews: [NSView?] {
    [trailingSidebar.view, leadingSidebar.view]
  }

  func isEventCoveringVisibleSidebar(_ event: NSEvent) -> Bool {
    sideBars.contains { panel in
      !panel.view.isHidden && event.inAnyOf([panel.view])
    }
  }

  private func side(for type: ViewType) -> Side {
    guard let vc = viewController(for: type) else { return .trailing }
    return vc.isLeading ? .leading : .trailing
  }

  // MARK: - Transitions

  // Both panels resize the same window. Keep at least one edge anchored until the
  // transition has finished its animation and restored its constraints.
  private var pendingTransitions: [@MainActor () async -> Void] = []
  private var isTransitioning = false

  private var isIdle: Bool {
    !isTransitioning && resizingSidebarSide == nil
  }

  private func enqueue(_ transition: @escaping @MainActor () async -> Void) {
    pendingTransitions.append(transition)
    processPendingTransitions()
  }

  private func processPendingTransitions() {
    guard isIdle, !pendingTransitions.isEmpty else { return }
    isTransitioning = true
    Task { @MainActor in
      defer { isTransitioning = false }
      while !pendingTransitions.isEmpty {
        let transition = pendingTransitions.removeFirst()
        await transition()
      }
    }
  }

  // MARK: - Mouse routing

  private func panelWithResizeHandle(at location: NSPoint) -> Panel? {
    sideBars.first {
      $0.isShowing && NSPointInRect(location, resizeHandleRect(for: $0.side))
    }
  }

  /// Returns true if the event was consumed by sidebar logic (caller should NOT call `super`).
  func handleMouseDown(_ event: NSEvent, at location: NSPoint) -> Bool {
    if let panel = panelWithResizeHandle(at: location) {
      guard isIdle else { return true }
      resizingSidebarSide = panel.side
      mainWindow.window?.disableCursorRects()
      NSCursor.setHiddenUntilMouseMoves(false)
      NSCursor.resizeLeftRight.set()
      return true
    } else if !isEventCoveringVisibleSidebar(event) && isAnyVisible {
      return true
    }
    return false
  }

  /// Returns true if the event was consumed (an in-progress sidebar resize).
  func handleMouseDragged(_ event: NSEvent) -> Bool {
    guard let side = resizingSidebarSide, let window = mainWindow.window else { return false }
    let panel = sideBar(for: side)
    guard let range = viewController(for: panel.viewType)?.widthRange else { return false }
    let x = event.locationInWindow.x
    let newWidth = (visuallyOnLeft(side) ? x : window.frame.width - x) - 2
    // The sidebar can grow only by the space left above the window's current minSize.
    let availableWidth = panel.width + max(0, window.frame.width - window.minSize.width)
    let maxWidth = availableWidth.clamped(to: range)
    let width = newWidth.clamped(to: range.lowerBound...maxWidth)
    guard width != panel.width else { return true }
    panel.width = width
    mainWindow.updateWindowMinSize()
    return true
  }

  /// Finish sidebar resizing.
  ///  - Returns: `true` if resizng has been finished, `false` if sidebars are not being resized.
  @discardableResult
  func finishResizing(at location: NSPoint? = nil) -> Bool {
    guard let side = resizingSidebarSide else { return false }
    resizingSidebarSide = nil
    let window = mainWindow.window
    window?.contentView?.layoutSubtreeIfNeeded()
    if let location, panelWithResizeHandle(at: location) != nil {
      NSCursor.resizeLeftRight.set()
    } else {
      NSCursor.arrow.set()
    }
    window?.enableCursorRects()
    window?.resetCursorRects()
    sideBar(for: side).saveWidth()
    processPendingTransitions()
    return true
  }

  /// Handles mouseUp for sidebar concerns (finishing a resize, or click-outside-to-dismiss).
  /// Returns true if the event was consumed.
  func handleMouseUp(_ event: NSEvent) -> Bool {
    if finishResizing(at: event.locationInWindow) {
      mainWindow.updateTimer(for: event)
      return true
    }
    let isSingleClick = event.clickCount <= 1 && mainWindow.videoView.lastEventId == event.eventNumber
    if isSingleClick && isAnyVisible && shouldSlideIn && !isEventCoveringVisibleSidebar(event) {
      hideAllSideBars()
      return true
    }
    return false
  }

  // MARK: - Geometry

  /// True when `side` ends up visually on the left after RTL mirroring is taken into account.
  private func visuallyOnLeft(_ side: Side) -> Bool {
    (side == .leading) != (mainWindow.videoView.userInterfaceLayoutDirection == .rightToLeft)
  }

  /// 4pt strip on the sidebar's inner edge (toward the video center) used as the resize handle.
  func resizeHandleRect(for side: Side) -> NSRect {
    let sf = sideBar(for: side).view.frame
    let originX = visuallyOnLeft(side) ? sf.maxX : sf.minX - 4
    return NSRect(x: originX, y: sf.minY, width: 4, height: sf.height)
  }

  func invalidateSlideInFallbacks() {
    for panel in sideBars {
      panel.didFallBackToSlideIn = false
    }
  }

  // MARK: - Sidebar animations

  private enum AnimationType {
    /// Move the panel inside the window, growing the window only if needed on show.
    case slideIn(windowFrame: NSRect?)
    /// Grow or shrink the window width while keeping the video width fixed.
    case slideOut(windowFrame: NSRect)
    /// Fade the panel in place, replacing `slideIn` when reduced motion is on.
    case fade(windowFrame: NSRect?)

    var windowFrame: NSRect? {
      switch self {
      case .slideOut(let frame): return frame
      case .slideIn(let frame), .fade(let frame): return frame
      }
    }
  }

  /// Check if the window's size is enough to display the sidebar inside.
  /// - Returns: A larger window size that accommodates the sidebar, or `nil` if the window size should not change.
  private func requiredWindowSizeToShowPanel(width: CGFloat) -> NSSize? {
    guard let window = mainWindow.window else { return nil }
    // The current minimum already includes the other sidebar's width if it's visible.
    let minWidth = window.minSize.width + width
    let frame = window.frame
    guard minWidth > frame.width else { return nil }

    // calculate the new frame based on min width
    return frame.size.grow(toSize: NSSize(width: minWidth, height: frame.height))
  }

  /// Expand or shrink the window along the sidebar's edge.
  /// - Returns: The frame after sliding out the sidebar, or `nil` if no sidebar should slide out.
  private func windowFrameForSlidingOut(_ panels: [Panel], showing: Bool, in window: NSWindow) -> NSRect? {
    let frame = mainWindow.fsState.priorWindowedFrame ?? window.frame
    var newFrame = frame

    if showing {
      // Showing panels
      for panel in panels {
        newFrame = newFrame.horizontallyResized(by: panel.width, fromLeft: visuallyOnLeft(panel.side))
      }
      // Fall back to moving the panel inside the window if expansion would exceed the screen.
      guard let screenFrame = (window.screen ?? NSScreen.main)?.visibleFrame,
            newFrame.width <= screenFrame.width else {
        panels.forEach { $0.didFallBackToSlideIn = true }
        return nil
      }
      newFrame.origin.x = newFrame.origin.x
        .clamped(to: screenFrame.minX...(screenFrame.maxX - newFrame.width))
    } else {
      // Hiding panels
      for panel in panels where !panel.didFallBackToSlideIn {
        newFrame = newFrame.horizontallyResized(by: -panel.width, fromLeft: visuallyOnLeft(panel.side))
      }
    }

    return newFrame == frame ? nil : newFrame
  }

  /// Decide the proper animation for showing or hiding the sidebar.
  /// If it should slide out, pin the video view so its layout stays stable during the animation.
  /// - Parameters:
  ///   - panels: The sidebar to show, or one or both sidebars to hide.
  ///   - viewController: The sidebar view to show, or `nil` when hiding.
  /// - Returns: The animation to perform, or `nil` if the transition should be cancelled.
  private func beginAnimation(for panels: [Panel], showing viewController: SidebarViewController?) -> AnimationType? {
    guard let window = mainWindow.window, let panel = panels.first,
          panels.allSatisfy({ $0.videoWidthConstraintForAnimation == nil }) else { return nil }

    if let viewController {
      panel.width = viewController.width
    }

    // Should we show the sidebar outside the window?
    if !shouldSlideIn, let newFrame = windowFrameForSlidingOut(panels, showing: viewController != nil, in: window) {
      // If windowed, pin the video view to stabilize its layout during animation.
      if mainWindow.fsState == .windowed {
        // With a mix of slide-in and slide-out, the video must grow as the inside panel closes.
        if panels.contains(where: { $0.didFallBackToSlideIn }) {
          return .slideIn(windowFrame: newFrame)
        }
        let container = mainWindow.videoViewContainer!
        panel.edgeConstraint.isActive = false
        panel.videoWidthConstraintForAnimation = container.widthAnchor.constraint(equalToConstant: container.frame.width)
        panel.videoWidthConstraintForAnimation!.isActive = true
        return .slideOut(windowFrame: newFrame)
      }

      // In full screen, record the frame and slide in instead.
      mainWindow.fsState.priorWindowedFrame = newFrame
    }

    // If showing the sidebar inside, also check if the window needs to grow.
    var newFrame: NSRect?
    let remainingWidth = window.frame.width - window.minSize.width
    if let viewController, mainWindow.fsState == .windowed, panel.width > remainingWidth {
      // If remaining width is not enough for the sidebar, try reduce its width
      panel.width = max(remainingWidth, viewController.widthRange.lowerBound)
      panel.saveWidth()
      if let screen = window.screen ?? NSScreen.main,
         let size = requiredWindowSizeToShowPanel(width: panel.width) {
        let frame = window.frame
        let resizedFrame = frame.centeredResize(to: size).constrain(in: screen.visibleFrame)
        if resizedFrame.width > frame.width {
          newFrame = resizedFrame
        }
      }
    }

    // Use fade animation when reduced motion is on and edge-to-edge video is enabled
    if shouldSlideIn && AccessibilityPreferences.motionReductionEnabled && !Preference.bool(for: PK.disableAnimations) {
      return .fade(windowFrame: newFrame)
    }
    return .slideIn(windowFrame: newFrame)
  }

  private func animate(_ panels: [Panel], using animation: AnimationType, showing: Bool) async {
    await NSAnimationContext.runAnimationGroup { context in
      context.duration = AccessibilityPreferences.adjustedDuration(SideBarAnimationDuration)
      context.timingFunction = CAMediaTimingFunction(name: .easeIn)

      // animate the window frame
      if let frame = animation.windowFrame {
        mainWindow.window?.animator().setFrame(frame, display: true)
      }

      // Animate each anchored sidebar. The pinned video width moves the unanchored panel.
      for panel in panels where panel.edgeConstraint.isActive {
        switch animation {
        case .slideOut, .slideIn:
          panel.edgeConstraint.animator().constant = showing ? panel.edgeOffsetVisible : panel.edgeOffsetHidden
        case .fade:
          if showing {
            panel.view.animator().isHidden = false
          } else {
            panel.view.animator().alphaValue = 0
          }
        }
      }
    }
  }

  /// Restore the sidebar's edge constraint and unfreeze the video view after resizing.
  private func endAnimation(for panel: Panel, edgeOffset: CGFloat) {
    panel.edgeConstraint.constant = edgeOffset

    guard let constraint = panel.videoWidthConstraintForAnimation else { return }
    constraint.isActive = false
    panel.videoWidthConstraintForAnimation = nil
    panel.edgeConstraint.isActive = true
  }

  // MARK: - Show

  /// Check if the screen size can fit the window with both sidebars showing, usually for portrait videos.
  /// If not, the other sidebar should be hidden before displaying this sidebar.
  private func shouldHideOtherSidebar(toShow viewController: SidebarViewController) -> Bool {
    guard mainWindow.fsState == .windowed, let window = mainWindow.window,
          let screen = window.screen ?? NSScreen.main else { return false }

    // Only check width if sliding out.
    if !shouldSlideIn, window.frame.width + viewController.width <= screen.visibleFrame.width {
      return false
    }
    let minWidth = viewController.widthRange.lowerBound
    guard let size = requiredWindowSizeToShowPanel(width: minWidth) else { return false }
    return size.height > screen.visibleFrame.height
  }

  private func replaceSideBar(with viewController: SidebarViewController, type: ViewType, in panel: Panel) {
    panel.viewType = type
    panel.view.setContent(viewController.view)
    viewController.view.padding(.all)
    viewController.downShift = 0
    NotificationCenter.default.post(name: .iinaSidebarStatusChanged, object: nil)
  }

  private func showSideBar(viewController: SidebarViewController, type: ViewType) async {
    let panel = sideBar(for: side(for: type))
    // Closing the other panel can free enough space to keep the requested width.
    if let other = sideBars.first(where: { $0.side != panel.side && $0.isShowing }),
       shouldHideOtherSidebar(toShow: viewController) {
      await hideSideBars([other])
      mainWindow.player.sendOSD(.cannotFitTwoSidebars)
    }

    guard let animation = beginAnimation(for: [panel], showing: viewController) else { return }

    if case .fade = animation {
      // move the panel directly to its visible position before revealing it
      panel.edgeConstraint.constant = panel.edgeOffsetVisible
      panel.view.isHidden = true
    } else {
      panel.edgeConstraint.constant = panel.edgeOffsetHidden
      panel.view.isHidden = false
    }

    // install the view
    panel.viewType = type
    panel.view.setContent(viewController.view)
    viewController.view.padding(.all)
    viewController.downShift = 0

    await animate([panel], using: animation, showing: true)
    endAnimation(for: panel, edgeOffset: panel.edgeOffsetVisible)
    mainWindow.updateWindowMinSize()
    mainWindow.window?.resetCursorRects()
    mainWindow.setWindowToolbar()
    NotificationCenter.default.post(name: .iinaSidebarStatusChanged, object: nil)
  }

  // MARK: - Hide

  private func beginHiding(_ panels: [Panel]) -> AnimationType? {
    guard let animation = beginAnimation(for: panels, showing: nil) else { return nil }
    for panel in panels {
      panel.viewType = .hidden
    }
    mainWindow.updateWindowMinSize()
    mainWindow.setWindowToolbar()
    return animation
  }

  private func finishHiding(_ panels: [Panel], resizeTo frame: NSRect? = nil) {
    for panel in panels {
      endAnimation(for: panel, edgeOffset: panel.edgeOffsetHidden)
      panel.didFallBackToSlideIn = false
      panel.view.subviews.removeAll()
      panel.view.isHidden = true
      // reset for fade animation
      panel.view.alphaValue = 1
    }
    // For an immediate hide, move both panels off-screen before displaying the smaller frame.
    if let frame {
      mainWindow.window?.setFrame(frame, display: true)
    }
    mainWindow.window?.resetCursorRects()
  }

  private func hideSideBars(_ panels: [Panel]) async {
    guard let animation = beginHiding(panels) else { return }
    await animate(panels, using: animation, showing: false)
    finishHiding(panels)
    NotificationCenter.default.post(name: .iinaSidebarStatusChanged, object: nil)
  }

  private func hideAllImmediately() {
    let panels = sideBars.filter { $0.isShowing }
    if let animation = beginHiding(panels) {
      finishHiding(panels, resizeTo: animation.windowFrame)
    }
    NotificationCenter.default.post(name: .iinaSidebarStatusChanged, object: nil)
  }

  /// Hide both sidebars together, then run `after` on the main thread.
  /// A nonanimated hide runs synchronously when no transition or drag is in progress.
  func hideAllSideBars(animate: Bool = true, after: @escaping () -> Void = {}) {
    // Music Mode can move the playlist view synchronously when the window is idle.
    if !animate && isIdle {
      hideAllImmediately()
      after()
      return
    }

    enqueue { [self] in
      if animate {
        await hideSideBars(sideBars.filter { $0.isShowing })
      } else {
        hideAllImmediately()
      }
      after()
    }
  }

  func hide(_ type: ViewType) {
    enqueue { [self] in
      if let panel = sideBars.first(where: { $0.viewType == type }) {
        await hideSideBars([panel])
      }
    }
  }

  // MARK: - High-level toggle

  /// Resolve the tab and visibility when this request runs, after earlier toggles have finished.
  func show(sidebar: ViewType? = nil, tab: String? = nil, hideIfAlreadyShown: Bool = true) {
    enqueue { [self] in
      guard mainWindow.loaded, mainWindow.player.info.state.active, !mainWindow.player.isInMiniPlayer,
            !mainWindow.interactiveMode.isActive else { return }

      let view: SidebarViewController
      if let sidebar {
        guard let vc = viewController(for: sidebar) else { return }
        view = vc
      } else {
        guard let tab, let vc = viewControllers.first(where: { $0.findTab(named: tab) != nil }) else { return }
        view = vc
      }
      let type = view.sidebarType
      let requestedTab = tab.flatMap(view.findTab(named:))
      guard tab == nil || requestedTab != nil else { return }

      if let panel = sideBars.first(where: { $0.viewType == type }) {
        if let requestedTab, view.currentTab.name != requestedTab.name {
          view.pleaseSwitchToTab(requestedTab)
        } else if hideIfAlreadyShown {
          await hideSideBars([panel])
        }
        return
      }

      if let requestedTab { view.pleaseSwitchToTab(requestedTab) }
      let panel = sideBar(for: side(for: type))
      if panel.viewType == .hidden {
        await showSideBar(viewController: view, type: type)
      } else {
        replaceSideBar(with: view, type: type, in: panel)
      }
    }
  }
}
