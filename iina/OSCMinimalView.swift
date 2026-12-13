//
//  OSCMinimalView.swift
//  iina
//
//  Created by Hechen Li on 2026-11-12.
//  Copyright © 2026 lhc. All rights reserved.
//


fileprivate extension LayoutValue {
  static let oscPaddingVertical = LayoutValue(6, 4)
  static let oscPaddingHorizontal = LayoutValue(10, 6)
  static let toolbarPaddingVertical = LayoutValue(8, 6)
  static let toolbarPaddingHorizontal = LayoutValue(12, 8)
}


class OSCMinimalView: NSView {
  weak var mainWindow: MainWindowController!
  private let prefObserver = Preference.Observer()

  private var progressView: TranslucentView!
  private var toolbarView: TranslucentView!
  private var playButtonView: TranslucentView!
  private var leftArrowView: TranslucentView!
  private var rightArrowView: TranslucentView!

  private var container: NSView!
  private var toolbarContainer: NSView!

  private var playSlider: TimeLabelOverflowedStackView!
  private var toolbar: NSStackView!
  private var playButton: NSStackView!
  private var leftArrow: NSStackView!
  private var rightArrow: NSStackView!

  private var leadingConstraint: NSLayoutConstraint?
  private var trailingConstraint: NSLayoutConstraint?

  init(mainWindow: MainWindowController) {
    self.mainWindow = mainWindow
    self.progressView = TranslucentView(liquidGlassCornerRadius: 24, vevCornerRadius: 12, padding: (0, 0))
    self.toolbarView = TranslucentView(liquidGlassCornerRadius: 24, vevCornerRadius: 12, padding: (0, 0))
    self.playButtonView = TranslucentView(liquidGlassCornerRadius: 32, padding: (0, 0))
    self.leftArrowView = TranslucentView(liquidGlassCornerRadius: 32, padding: (0, 0))
    self.rightArrowView = TranslucentView(liquidGlassCornerRadius: 32, padding: (0, 0))

    super.init(frame: .zero)

    postsFrameChangedNotifications = true
    translatesAutoresizingMaskIntoConstraints = false

    NotificationCenter.default.addObserver(
      forName: NSView.frameDidChangeNotification,
      object: self,
      queue: .main
    ) { [unowned self] _ in
      updateViewVisibility()
    }

    self.container = NSView()
    container.translatesAutoresizingMaskIntoConstraints = false
    self.toolbarContainer = NSView()
    toolbarContainer.translatesAutoresizingMaskIntoConstraints = false

    self.toolbar = NSStackView()
    self.playButton = NSStackView()
    playButton.translatesAutoresizingMaskIntoConstraints = false
    self.leftArrow = NSStackView()
    leftArrow.translatesAutoresizingMaskIntoConstraints = false
    self.rightArrow = NSStackView()
    rightArrow.translatesAutoresizingMaskIntoConstraints = false

    self.playSlider = TimeLabelOverflowedStackView()
    playSlider.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(playSlider)
    playSlider.padding(.vertical(.oscPaddingVertical), .horizontal(.oscPaddingHorizontal))

    self.toolbar = NSStackView()
    toolbar.translatesAutoresizingMaskIntoConstraints = false
    toolbarContainer.addSubview(toolbar)
    toolbar.padding(.vertical(.toolbarPaddingVertical), .horizontal(.toolbarPaddingHorizontal))

    progressView.setContent(container)
    toolbarView.setContent(toolbarContainer)
    playButtonView.setContent(playButton)
    leftArrowView.setContent(leftArrow)
    rightArrowView.setContent(rightArrow)

    addSubview(progressView)
    progressView.padding(.bottom(10), .horizontal(12))

    addSubview(toolbarView)
    toolbarView.padding(.trailing(12))
    toolbarView.spacing(.bottom(12), to: progressView)

    addSubview(playButtonView)
    playButtonView.center(.x).center(.y)

    addSubview(leftArrowView)
    leftArrowView.center(.y, with: playButtonView).spacing(.trailing(20), to: playButtonView)

    addSubview(rightArrowView)
    rightArrowView.center(.y, with: playButtonView).spacing(.leading(20), to: playButtonView)

    prefObserver.add(.useLiquidGlassOSC, runNow: true) { [unowned self] _ in
      let style: TranslucentView.Style = Preference.liquidGlass(.osc) ? .liquidGlass : .visualEffect
      [progressView, toolbarView, playButtonView, leftArrowView, rightArrowView].forEach {
        $0?.setStyle(style)
      }
    }

    prefObserver.add(.controlBarToolbarButtons, runNow: true) { [unowned self] _ in
      updateViewVisibility()
    }
  }

  @MainActor required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func updateViewVisibility() {
    toolbarView.isHidden = frame.height < 280 || Preference.oscToolbarButtons.isEmpty
    progressView.isHidden = frame.height < 180
  }
}


extension OSCMinimalView: OSCViewContainer {
  var oscViews: [NSView?] {
    [progressView, toolbarView, playButtonView, leftArrowView, rightArrowView]
  }

  private func ensureHorizontalConstraints() {
    guard let superview else { return }
    if leadingConstraint == nil {
      let constraint = leadingAnchor.constraint(equalTo: superview.leadingAnchor, constant: 0)
      constraint.isActive = true
      leadingConstraint = constraint
    }
    if trailingConstraint == nil {
      let constraint = superview.trailingAnchor.constraint(equalTo: trailingAnchor, constant: 0)
      constraint.isActive = true
      trailingConstraint = constraint
    }
  }

  func setup(osc: OSCController, isActive: Bool) {
    ensureHorizontalConstraints()
    guard isActive else { return }

    osc.playControlView.setVisibilityPriority(.notVisible, for: osc.speedLabelLeftContainer)
    osc.playControlView.setVisibilityPriority(.notVisible, for: osc.speedLabelRightContainer)
    playSlider.addView(osc.volumeView, in: .trailing)
    playSlider.addView(osc.sliderView, in: .leading)
    playSlider.setClippingResistancePriority(.defaultLow, for: .horizontal)
    playSlider.setVisibilityPriority(.mustHold, for: osc.sliderView)
    playSlider.setVisibilityPriority(.oscDetachEarly, for: osc.volumeView)

    toolbar.addView(osc.toolbarView, in: .center)
    // toolbarView can be hidden in other OSC
    osc.toolbarView.isHidden = false
    playButton.addView(mainWindow.playButton, in: .center)
    leftArrow.addView(osc.leftArrowButton, in: .center)
    rightArrow.addView(osc.rightArrowButton, in: .center)
  }

  func detachAllComponents() {
    [playSlider, toolbar, playButton, leftArrow, rightArrow].forEach { v in
      v.views.forEach(v.removeView)
    }
  }

  func setLeadingConstraint(_ constant: CGFloat, animated: Bool = true) {
    ensureHorizontalConstraints()
    if animated {
      leadingConstraint?.animator().constant = constant
    } else {
      leadingConstraint?.constant = constant
    }
  }

  func setTrailingConstraint(_ constant: CGFloat, animated: Bool = true) {
    ensureHorizontalConstraints()
    if animated {
      trailingConstraint?.animator().constant = constant
    } else {
      trailingConstraint?.constant = constant
    }
  }
}
