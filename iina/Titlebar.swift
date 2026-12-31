//
//  Titlebar.swift
//  iina
//
//  Created by Hechen Li on 2026-06-01.
//  Copyright © 2026 lhc. All rights reserved.
//

fileprivate let TitleBarHeightNormal: CGFloat = {
  if #available(macOS 26, *) {
    return 32
  }
  return 28
}()

fileprivate extension LayoutValue {
  static let titlebarHeight = LayoutValue(TitleBarHeightNormal + 8, TitleBarHeightNormal)
  static let oscBottomMargin = LayoutValue(10, 6)
}


class Titlebar: NSView {
  /// Minimum distance from the window edge to clear the traffic lights.
  private static let docIconLeadingPadding: CGFloat = 86

  private let accessoryIconConfig = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)

  let useSystemTitle = false

  var isTransparent = false {
    didSet {
      updateShadow()
    }
  }

  weak var mainWindow: MainWindowController!

  private var background: NSVisualEffectView
  private var titleBarBottomBorder: NSBox

  private var onTopButton: NSButton
  private var removeBlackBarButton: NSButton

  private var container: NSStackView!
  private var titlebarContainer: NSView!
  private var titleHeightConstraint: NSLayoutConstraint!
  private var topConstraint: NSLayoutConstraint!
  private var verticalConstraint: NSLayoutConstraint!
  private var titleTextField: NSTextField!
  private var docIcon: NSImageView!

  var oscView: TimeLabelOverflowedStackView!
  private var oscContainer: NSView!

  init(mainWindow: MainWindowController) {
    self.mainWindow = mainWindow

    let window = mainWindow.window!

    self.background = NSVisualEffectView()
    background.translatesAutoresizingMaskIntoConstraints = false

    self.titleBarBottomBorder = NSBox()
    titleBarBottomBorder.translatesAutoresizingMaskIntoConstraints = false

    self.onTopButton = NSButton(
      image: .sf("pin", withConfiguration: accessoryIconConfig)!,
      target: mainWindow,
      action: #selector(MainWindowController.ontopButtonAction)
    )

    self.removeBlackBarButton = NSButton(
      image: .sf("remove.blackbars", withConfiguration: accessoryIconConfig)!,
      target: mainWindow,
      action: #selector(MainWindowController.removeVideoViewBlackBars)
    )

    super.init(frame: .zero)

    translatesAutoresizingMaskIntoConstraints = false

    background.blendingMode = .withinWindow
    background.material = .titlebar
    background.wantsLayer = true
    background.layerContentsRedrawPolicy = .onSetNeedsDisplay
    background.state = .active
    addSubview(background)
    background.padding(.top, .bottom(1))

    titleBarBottomBorder.boxType = .separator
    addSubview(titleBarBottomBorder)
    titleBarBottomBorder.fillColor = .titleBarBorder
    titleBarBottomBorder.padding(.horizontal, .bottom).size(height: 1)

    onTopButton.size(height: 16)
    onTopButton.imageScaling = .scaleProportionallyDown
    onTopButton.translatesAutoresizingMaskIntoConstraints = false
    onTopButton.bezelStyle = .smallSquare
    onTopButton.isBordered = false
    updateOnTopIcon()

    removeBlackBarButton.size(height: 16)
    removeBlackBarButton.imageScaling = .scaleProportionallyDown
    removeBlackBarButton.translatesAutoresizingMaskIntoConstraints = false
    removeBlackBarButton.bezelStyle = .smallSquare
    removeBlackBarButton.isBordered = false
    updateRemoveBlackBarButton()

    if useSystemTitle {
      let titlebarAccessoryViewController = NSTitlebarAccessoryViewController()
      titlebarAccessoryViewController.view = onTopButton
      titlebarAccessoryViewController.layoutAttribute = .right
      mainWindow.window!.addTitlebarAccessoryViewController(titlebarAccessoryViewController)
    } else {
      window.titleVisibility = .hidden

      //
      // titlebarContainer [-(leading)-[docIcon]-[titleTextField]] \                       |
      //                   --------------------------------------  | container -(trailing)-|
      //      oscContainer [-(leading)-[         oscView        ]] /                       |
      //
      self.container = NSStackView()
      container.translatesAutoresizingMaskIntoConstraints = false
      addSubview(container)
      container.orientation = .vertical
      container.alignment = .centerX
      container.spacing = 0
      container.padding(.bottom).padding(.horizontal, from: background)
      topConstraint = container.topAnchor.constraint(equalTo: topAnchor)
      topConstraint.isActive = true

      // title bar

      self.titlebarContainer = NSView()
      titlebarContainer.translatesAutoresizingMaskIntoConstraints = false
      container.addArrangedSubview(titlebarContainer)
      titlebarContainer.padding(.horizontal)
      titleHeightConstraint = titlebarContainer.heightAnchor.constraint(equalToConstant: 0)
      LayoutValue.titlebarHeight.use { [weak self] value in
        self?.titleHeightConstraint.constant = value
      }
      titleHeightConstraint.isActive = true

      self.docIcon = NSImageView()
      docIcon.translatesAutoresizingMaskIntoConstraints = false
      titlebarContainer.addSubview(docIcon)
      docIcon.padding(.leading(greaterThan: Titlebar.docIconLeadingPadding), from: self)
        .padding(.leading(greaterThan: 8))
        .center(.y).size(width: 16, height: 16)

      self.titleTextField = NSTextField(labelWithString: window.title)
      titleTextField.translatesAutoresizingMaskIntoConstraints = false
      titleTextField.font = .titleBarFont(ofSize: 13)
      titleTextField.lineBreakMode = .byTruncatingMiddle
      titleTextField.setContentCompressionResistancePriority(.init(200), for: .horizontal)
      titleTextField.setContentHuggingPriority(.defaultHigh, for: .horizontal)
      titlebarContainer.addSubview(titleTextField)
      titleTextField.spacing(.leading(2), to: docIcon).center(.y)

      if #available(macOS 26.0, *) {
        // prefer aligning to the sidebar when the traffic lights are not between them
        let leading = docIcon.leadingAnchor.constraint(equalTo: titlebarContainer.leadingAnchor, constant: 8)
        leading.priority = .defaultLow
        leading.isActive = true
      } else {
        // on macOS 15 or below, titlebar is centered
        let centerConstraint = titleTextField.centerXAnchor.constraint(equalTo: titlebarContainer.centerXAnchor)
        centerConstraint.priority = .defaultLow
        centerConstraint.isActive = true
        titleTextField.setContentCompressionResistancePriority(.init(300), for: .horizontal)
      }

      let accessoryView = NSStackView(views: [removeBlackBarButton, onTopButton])
      accessoryView.translatesAutoresizingMaskIntoConstraints = false
      accessoryView.orientation = .horizontal
      accessoryView.spacing = 8

      titlebarContainer.addSubview(accessoryView)
      accessoryView.padding(.trailing(8)).center(.y)
      titleTextField.spacing(.trailing(greaterThan: 8), to: accessoryView)

      // osc

      self.oscContainer = NSView()
      oscContainer.translatesAutoresizingMaskIntoConstraints = false
      container.addArrangedSubview(oscContainer)
      oscContainer.padding(.horizontal)
      self.oscView = TimeLabelOverflowedStackView()
      oscView.translatesAutoresizingMaskIntoConstraints = false
      oscContainer.addSubview(oscView)
      oscView.padding(.horizontal(6), .top, .bottom(.oscBottomMargin)).size(height: 24)
    }

    updateShadow()
  }
  
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func setupConstraints() {
    padding(.horizontal)
    mainWindow.sidebars.pinBetweenSidebars(background)
  }

  private func updateVerticalConstraint(isDisplaying: Bool) {
    guard let superview else { return }
    if let verticalConstraint {
      superview.removeConstraint(verticalConstraint)
    }
    if isDisplaying {
      verticalConstraint = topAnchor.constraint(equalTo: superview.topAnchor)
    } else {
      verticalConstraint = bottomAnchor.constraint(equalTo: superview.topAnchor)
    }
    verticalConstraint.isActive = true
  }

  func update(hasOSC: Bool, inFullScreen: Bool) {
    // when in full screen, the OSC should have a top padding
    topConstraint.constant = inFullScreen ? 8 : 0
    // show/hide title or OSC
    container.setVisibilityPriority(.mustHold, for: titlebarContainer)
    if hasOSC {
      container.setVisibilityPriority(.mustHold, for: oscContainer)
      if inFullScreen {
        container.setVisibilityPriority(.notVisible, for: titlebarContainer)
      }
    } else {
      container.setVisibilityPriority(.notVisible, for: oscContainer)
    }
    // show systsem titlebar when in fullscreen
    if !useSystemTitle {
      window?.titleVisibility = inFullScreen ? .visible : .hidden
    }
    // update vertical constraint
    updateVerticalConstraint(isDisplaying: !inFullScreen || hasOSC)
  }

  func updateOnTopIcon() {
    let isOntop = mainWindow.isOntop
    onTopButton.isHidden = Preference.bool(for: .alwaysShowOnTopIcon) ? false : !isOntop
    onTopButton.image = isOntop ?
      .sf("pin.fill", withConfiguration: accessoryIconConfig) :
      .sf("pin", withConfiguration: accessoryIconConfig)
  }

  func updateRemoveBlackBarButton() {
    let shouldShow = Preference.unlockWindowAspectRatio
    removeBlackBarButton.isHidden = !shouldShow
  }

  func updateTitle() {
    guard let titleTextField,
          let docIcon,
          let window = mainWindow.window else { return }

    let info = mainWindow.player.info
    titleTextField.stringValue = if info.isNetworkResource {
      mainWindow.player.getMediaTitle()
    } else if let url = info.currentURL {
      FileManager.default.displayName(atPath: url.path)
    } else {
      ""
    }

    let filename = window.representedFilename
    docIcon.image = filename.isEmpty ? nil : NSWorkspace.shared.icon(forFile: filename)
  }

  override func rightMouseDown(with event: NSEvent) {
    // docIcon/titleTextField are children of titlebarContainer, so their frames are in the
    // container's coordinate space — not the titlebar's. Convert the click into the container
    // before hit-testing.
    let point = titlebarContainer.convert(event.locationInWindow, from: nil)

    if docIcon.frame.contains(point) || titleTextField.frame.contains(point) {
      showPathMenu()
    }
  }

  override func mouseDown(with event: NSEvent) {
    let point = titlebarContainer.convert(event.locationInWindow, from: nil)

    if event.modifierFlags.contains(.command)
        && (docIcon.frame.contains(point) || titleTextField.frame.contains(point)) {
      showPathMenu()
    }
  }

  override func rightMouseUp(with event: NSEvent) {}

  private func showPathMenu() {
    guard let filename = mainWindow.window?.representedFilename else { return }

    let menu = NSMenu()
    menu.autoenablesItems = false

    let url = URL(fileURLWithPath: filename)
    let point = NSPoint(x: -30, y: 0)  // make sure the first menu item is at the title's position

    var current = url.standardizedFileURL
    var components: [URL] = []

    while true {
      components.append(current)
      let parent = current.deletingLastPathComponent()
      if parent.path == "/" { break }  // reached root
      current = parent
    }

    for (index, pathURL) in components.enumerated() {
      let item = NSMenuItem()
      item.title = FileManager.default.displayName(atPath: pathURL.path)
      item.image = NSWorkspace.shared.icon(forFile: pathURL.path)
      item.image?.size = NSSize(width: 16, height: 16)
      if #available(macOS 27.0, *) {
        item.preferredImageVisibility = .visible
      }
      // Choosing a folder reveals the next path component in it; the document itself does nothing.
      if index > 0 {
        item.representedObject = components[index - 1]
        item.target = self
        item.action = #selector(revealInFinder(_:))
      }
      menu.addItem(item)
    }

    menu.popUp(positioning: nil, at: point, in: titleTextField)
  }

  @objc private func revealInFinder(_ sender: NSMenuItem) {
    guard let url = sender.representedObject as? URL else { return }
    NSWorkspace.shared.activateFileViewerSelecting([url])
  }

  private func updateShadow() {
    if isTransparent {
      let shadow = NSShadow()
      shadow.shadowColor = .black
      shadow.shadowBlurRadius = 8
      shadow.shadowOffset = .zero
      titleTextField.shadow = shadow
    } else {
      titleTextField.shadow = nil
    }
  }
}


extension Titlebar: OSCViewContainer {
  var oscViews: [NSView?] {
    []
  }

  func setup(osc: OSCController, isActive: Bool) {
    guard isActive else { return }

    osc.attachComponents(in: oscView)
  }

  func detachAllComponents() {
    oscView.views.forEach(oscView.removeView)
  }
}
