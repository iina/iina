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

    var widthConstraint: NSLayoutConstraint!

    /// Pins the sidebar to its window edge: for a right-side panel it pins
    /// the right edge, for a left-side panel it pins the left edge.
    var edgeConstraint: NSLayoutConstraint!
    /// The edge offset is a small value (zero under current design) when it's visible.
    var edgeOffsetVisible: CGFloat { 0 }
    /// The edge offset is `-width` when hidden beyond the window frame.
    var edgeOffsetHidden: CGFloat { -widthConstraint.constant }

    /// A constraint added to the video view during animation for freezing its position.
    var videoWidthConstraintForAnimation: NSLayoutConstraint?

    init(side: Side, view: SideBarContainer) {
      self.side = side
      self.view = view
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
  private(set) var resizingSidebarSide: Side? {
    didSet {
      if resizingSidebarSide != nil {
        mainWindow.window?.disableCursorRects()
        NSCursor.resizeLeftRight.push()
      } else {
        NSCursor.pop()
        mainWindow.window?.resetCursorRects()
        mainWindow.window?.enableCursorRects()
      }
    }
  }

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
    sideBars.contains { $0.viewType != .hidden }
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

  // Both panels resize the same window. Keep one edge anchored until the other panel
  // has finished its animation and restored its constraints.
  private var pendingTransitions: [@MainActor () async -> Void] = []
  private var isTransitioning = false

  private func enqueue(_ transition: @escaping @MainActor () async -> Void) {
    pendingTransitions.append(transition)
    processPendingTransitions()
  }

  private func processPendingTransitions() {
    guard !isTransitioning, resizingSidebarSide == nil, !pendingTransitions.isEmpty else { return }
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

  /// Returns true if the event was consumed by sidebar logic (caller should NOT call `super`).
  func handleMouseDown(_ event: NSEvent, at location: NSPoint) -> Bool {
    if let panel = sideBars.first(where: {
      $0.viewType != .hidden && NSPointInRect(location, resizeHandleRect(for: $0.side))
    }) {
      guard !isTransitioning else { return true }
      resizingSidebarSide = panel.side
      return true
    } else if !isEventCoveringVisibleSidebar(event) && isAnyVisible {
      return true
    }
    return false
  }

  /// Returns true if the event was consumed (an in-progress sidebar resize).
  func handleMouseDragged(_ event: NSEvent) -> Bool {
    guard let side = resizingSidebarSide else { return false }
    let panel = sideBar(for: side)
    guard let range = viewController(for: panel.viewType)?.widthRange else { return false }
    let x = event.locationInWindow.x
    let newWidth = (visuallyOnLeft(side) ? x : mainWindow.window!.frame.width - x) - 2
    let maxWidth = max(range.lowerBound, min(sidebarMaxWidth, range.upperBound))
    panel.widthConstraint.constant = newWidth.clamped(to: range.lowerBound...maxWidth)
    return true
  }

  /// Closing a window mid-drag can prevent mouseUp from reaching the controller.
  @discardableResult
  func finishResizing() -> Bool {
    guard let side = resizingSidebarSide else { return false }
    resizingSidebarSide = nil
    let panel = sideBar(for: side)
    let key: Preference.Key = side == .leading ? .leadingSidebarWidth : .trailingSidebarWidth
    Preference.set(Int(panel.widthConstraint.constant), for: key)
    processPendingTransitions()
    return true
  }

  /// Handles mouseUp for sidebar concerns (finishing a resize, or click-outside-to-dismiss).
  /// Returns true if the event was consumed.
  func handleMouseUp(_ event: NSEvent) -> Bool {
    if finishResizing() { return true }
    let isSingleClick = event.clickCount <= 1 && mainWindow.videoView.lastEventId == event.eventNumber
    if isSingleClick && isAnyVisible && Preference.bool(for: .edgeToEdgeVideo) && !isEventCoveringVisibleSidebar(event) {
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

  private var sidebarMaxWidth: CGFloat {
    guard let window = mainWindow.window else { return .greatestFiniteMagnitude }
    return window.frame.width * 0.8
  }

  // MARK: - Window resizing

  /// Calculate the window's minimum width when the sidebar slides in.
  /// - Returns: The new window frame, or nil if the window don't need to grow.
  private func windowFrameForSlidingIn(_ panel: Panel) -> NSRect? {
    guard mainWindow.fsState == .windowed, let window = mainWindow.window,
          let screen = window.screen ?? NSScreen.main else { return nil }

    // get width of the other sidebar
    let otherSidebar = panel.side == .leading ? trailingSidebar : leadingSidebar
    let otherWidth = otherSidebar.viewType == .hidden ? 0 : otherSidebar.widthConstraint.constant
    // min width = window.minSize + two sidebar widths
    let minWidth = panel.widthConstraint.constant + otherWidth + window.minSize.width
    let frame = window.frame
    guard frame.width < minWidth else { return nil }

    let size = frame.size.grow(toSize: NSSize(width: minWidth, height: frame.height))
    let newFrame = frame.centeredResize(to: size).constrain(in: screen.visibleFrame)
    return newFrame.width > frame.width ? newFrame : nil
  }

  /// If the sidebar will slide out, pin the video view while the window expands or shrinks by the sidebar's width.
  /// - Parameters:
  ///   - panel: the sidebar panel being animated
  ///   - delta: the changing width, typically the sidebar's width
  /// - Returns: The new window frame, or nil if the panel should slide inside the window.
  private func beginWindowResize(for panel: Panel, by delta: CGFloat) -> NSRect? {
    let shouldResizeWindow = !Preference.bool(for: .edgeToEdgeVideo)
    guard shouldResizeWindow, let window = mainWindow.window else { return nil }

    // calculate new frame
    let fromLeft = visuallyOnLeft(panel.side)
    let frame = mainWindow.fsState.priorWindowedFrame ?? window.frame
    var newFrame = frame.horizontallyResized(by: delta, fromLeft: fromLeft)
    if delta > 0 {
      let screenFrame = (window.screen ?? NSScreen.main!).visibleFrame
      // too wide for the screen; fall back to laying out the sidebar inside the window
      guard newFrame.width <= screenFrame.width else { return nil }
      newFrame.origin.x = newFrame.origin.x.clamped(to: screenFrame.minX...(screenFrame.maxX - newFrame.width))
    }
    guard mainWindow.fsState == .windowed else {
      mainWindow.fsState.priorWindowedFrame = newFrame
      return nil
    }

    // pin the video view
    guard panel.videoWidthConstraintForAnimation == nil else { return newFrame }
    let container = mainWindow.videoViewContainer!
    panel.edgeConstraint.isActive = false
    panel.videoWidthConstraintForAnimation = container.widthAnchor.constraint(equalToConstant: container.frame.width)
    panel.videoWidthConstraintForAnimation!.isActive = true
    return newFrame
  }

  /// Restore the sidebar's edge constraint and unfreeze the video view after resizing.
  private func endWindowResize(for panel: Panel, edgeOffset: CGFloat) {
    panel.edgeConstraint.constant = edgeOffset

    guard let constraint = panel.videoWidthConstraintForAnimation else { return }
    constraint.isActive = false
    panel.videoWidthConstraintForAnimation = nil
    panel.edgeConstraint.isActive = true
  }

  // MARK: - Show

  /// Use fade animation when reduced motion is on and edge-to-edge video is off.
  private func shouldUseFadeAnimation(newWindowFrame: NSRect?) -> Bool {
    newWindowFrame == nil && AccessibilityPreferences.motionReductionEnabled && !Preference.bool(for: PK.disableAnimations)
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
    let width = viewController.width

    // get the new window frame
    panel.widthConstraint.constant = width
    panel.edgeConstraint.constant = panel.edgeOffsetHidden
    let slideOutFrame = beginWindowResize(for: panel, by: width)
    // if sliding in, also check if window needs to grow
    let newWindowFrame = slideOutFrame ?? windowFrameForSlidingIn(panel)

    // if use fade animation, move the panel to visible position directly
    let useFade = shouldUseFadeAnimation(newWindowFrame: newWindowFrame)
    if useFade {
      panel.edgeConstraint.constant = panel.edgeOffsetVisible
    }
    panel.view.isHidden = useFade

    // install the view
    panel.viewType = type
    panel.view.setContent(viewController.view)
    viewController.view.padding(.all)
    viewController.downShift = 0

    await NSAnimationContext.runAnimationGroup { context in
      context.duration = AccessibilityPreferences.adjustedDuration(SideBarAnimationDuration)
      context.timingFunction = CAMediaTimingFunction(name: .easeIn)
      // animate the window frame
      // if sliding out, this is only needed transition
      if let newWindowFrame {
        mainWindow.window?.animator().setFrame(newWindowFrame, display: true)
      }
      // animate the sidebar
      if useFade {
        // fade
        panel.view.animator().isHidden = false
      } else if slideOutFrame == nil {
        // slide in
        panel.edgeConstraint.animator().constant = panel.edgeOffsetVisible
      }
    }
    endWindowResize(for: panel, edgeOffset: panel.edgeOffsetVisible)
    mainWindow.window?.resetCursorRects()
    mainWindow.setWindowToolbar()
    NotificationCenter.default.post(name: .iinaSidebarStatusChanged, object: nil)
  }

  // MARK: - Hide

  private func beginHiding(_ panel: Panel) -> NSRect? {
    panel.viewType = .hidden
    mainWindow.setWindowToolbar()
    return beginWindowResize(for: panel, by: panel.edgeOffsetHidden)
  }

  private func finishHiding(_ panel: Panel) {
    endWindowResize(for: panel, edgeOffset: panel.edgeOffsetHidden)
    panel.view.subviews.removeAll()
    panel.view.isHidden = true
    // reset for fade animation
    panel.view.alphaValue = 1
    mainWindow.window?.resetCursorRects()
  }

  private func hideSideBar(_ panel: Panel) async {
    let windowFrame = beginHiding(panel)
    let useFade = shouldUseFadeAnimation(newWindowFrame: windowFrame)

    await NSAnimationContext.runAnimationGroup { context in
      context.duration = AccessibilityPreferences.adjustedDuration(SideBarAnimationDuration)
      context.timingFunction = CAMediaTimingFunction(name: .easeIn)
      if let windowFrame {
        mainWindow.window?.animator().setFrame(windowFrame, display: true)
      } else if useFade {
        panel.view.animator().alphaValue = 0
      } else {
        panel.edgeConstraint.animator().constant = panel.edgeOffsetHidden
      }
    }
    finishHiding(panel)
    NotificationCenter.default.post(name: .iinaSidebarStatusChanged, object: nil)
  }

  private func hideAllImmediately() {
    for panel in sideBars where panel.viewType != .hidden {
      if let frame = beginHiding(panel) {
        mainWindow.window?.setFrame(frame, display: true)
      }
      finishHiding(panel)
    }
    NotificationCenter.default.post(name: .iinaSidebarStatusChanged, object: nil)
  }

  /// If `animate` is true, hide all sidebars synchronously.
  /// If false, hide all sidebars  and run the after block on the main thread.
  func hideAllSideBars(animate: Bool = true, after: @escaping () -> Void = {}) {
    // Music Mode can move the playlist view synchronously when the window is idle.
    if !isTransitioning, resizingSidebarSide == nil, !animate || !isAnyVisible {
      if !animate { hideAllImmediately() }
      after()
      return
    }

    enqueue { [self] in
      if animate {
        for panel in sideBars where panel.viewType != .hidden {
          await hideSideBar(panel)
        }
      } else {
        hideAllImmediately()
      }
      after()
    }
  }

  func hide(_ type: ViewType) {
    enqueue { [self] in
      if let panel = sideBars.first(where: { $0.viewType == type }) {
        await hideSideBar(panel)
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
          await hideSideBar(panel)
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
