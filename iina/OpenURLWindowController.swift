//
//  OpenURLWindowController.swift
//  iina
//
//  Created by Collider LI on 25/8/2018.
//  Copyright © 2018 lhc. All rights reserved.
//

import Cocoa

fileprivate let ui = UIHelper(scope: "open_url")
fileprivate let urlFont = NSFont.systemFont(ofSize: 20)
fileprivate let margin: CGFloat = 16
fileprivate let sectionSpacing: CGFloat = 24

class OpenURLWindowController: NSWindowController, NSTextFieldDelegate, NSControlTextEditingDelegate, NSWindowDelegate {

  private let urlStackView = NSStackView()
  private let httpPrefixTextField = NSTextField(labelWithString: "http://")
  private let urlField = NSTextField()
  private let usernameField = NSTextField()
  private let passwordField = NSSecureTextField()
  private let rememberPasswordCheckBox = NSButton(checkboxWithTitle: ui.localized("remember_password"), target: nil, action: nil)
  private let errorMessageLabel = NSTextField(labelWithString: "")
  private let openButton = ui.button("open")

  private let overlayView = NSVisualEffectView()
  private let loadingMediaProgressIndicator = NSProgressIndicator()

  var isAlternativeAction = false

  var playerCore: PlayerCore?
  var loadingURL: String?

  private var invalidURLMessage: String {
    NSLocalizedString("alert.invalid_url", comment: "The URL is invalid.")
  }

  private var failedToOpenURLMessage: String {
    NSLocalizedString("alert.error_open", comment: "Cannot open file or stream!")
  }

  init() {
    let window = CommonWindow(
      contentRect: NSRect(x: 0, y: 0, width: 576, height: 262),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: true
    )
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = true
    window.collectionBehavior = [.fullScreenNone]
    for button: NSWindow.ButtonType in [.closeButton, .miniaturizeButton, .zoomButton] {
      window.standardWindowButton(button)?.isHidden = true
    }
    super.init(window: window)
    setUpViews(in: window.contentView!)
    window.center()
    window.setFrameAutosaveName("IINAOpenURLWindow")
    window.delegate = self
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func setUpViews(in contentView: NSView) {
    let mainView = NSVisualEffectView()
    for view in [mainView, overlayView] {
      view.translatesAutoresizingMaskIntoConstraints = false
      view.blendingMode = .behindWindow
      view.material = .underWindowBackground
      view.state = .active
      contentView.addSubview(view)
      view.padding(.all)
    }
    overlayView.isHidden = true

    // URL
    httpPrefixTextField.font = urlFont
    httpPrefixTextField.textColor = .secondaryLabelColor

    urlField.font = urlFont
    urlField.placeholderString = ui.localized("url_placeholder")
    urlField.isBezeled = false
    urlField.drawsBackground = false
    urlField.focusRingType = .none
    urlField.usesSingleLineMode = true
    urlField.cell?.isScrollable = true
    urlField.delegate = self

    urlStackView.translatesAutoresizingMaskIntoConstraints = false
    urlStackView.orientation = .horizontal
    urlStackView.alignment = .firstBaseline
    urlStackView.spacing = 4
    urlStackView.detachesHiddenViews = true
    urlStackView.addView(httpPrefixTextField, in: .leading)
    urlStackView.addView(urlField, in: .leading)
    urlStackView.setVisibilityPriority(.notVisible, for: httpPrefixTextField)

    errorMessageLabel.translatesAutoresizingMaskIntoConstraints = false
    errorMessageLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    errorMessageLabel.controlSize = .small
    errorMessageLabel.textColor = .systemRed
    errorMessageLabel.isHidden = true

    // HTTP authentication
    for field in [usernameField, passwordField] {
      field.usesSingleLineMode = true
      field.cell?.isScrollable = true
    }

    let authLabel = ui.label("http_auth", font: .boldSystemFont(ofSize: NSFont.systemFontSize), canCompress: false)

    let usernameColumn = ui.vStack(
      UIHelper.shared.label("general.username", isSmall: true, canCompress: false), usernameField
    )
    let passwordColumn = ui.vStack(
      UIHelper.shared.label("general.password", isSmall: true, canCompress: false), passwordField
    )
    usernameField.padding(.horizontal)
    passwordField.padding(.horizontal)
    let fieldsStack = ui.hStack(align: .firstBaseline, spacing: 16, usernameColumn, passwordColumn)
    fieldsStack.distribution = .fillEqually
    // Stack views and checkboxes hug weakly by default, which would let the window stretch vertically.
    for stack in [usernameColumn, passwordColumn, fieldsStack] {
      stack.setHuggingPriority(.defaultHigh, for: .vertical)
    }

    rememberPasswordCheckBox.translatesAutoresizingMaskIntoConstraints = false
    rememberPasswordCheckBox.setContentHuggingPriority(.defaultHigh, for: .vertical)

    let box = NSBox()
    box.translatesAutoresizingMaskIntoConstraints = false
    box.titlePosition = .noTitle
    box.contentViewMargins = NSSize(width: margin, height: margin)
    let boxContent = box.contentView!
    boxContent.addSubview(fieldsStack)
    boxContent.addSubview(rememberPasswordCheckBox)
    fieldsStack.padding(.top, .horizontal)
    rememberPasswordCheckBox.spacing(.top(16), to: fieldsStack)
      .padding(.leading, .trailing(greaterThan: 0), .bottom)

    urlField.nextKeyView = usernameField
    usernameField.nextKeyView = passwordField
    passwordField.nextKeyView = urlField

    // Buttons
    let cancelButton = UIHelper.shared.button("general.cancel", target: self, action: #selector(cancelBtnAction(_:)))
    cancelButton.keyEquivalent = "\u{1b}"
    openButton.target = self
    openButton.action = #selector(openBtnAction(_:))
    openButton.keyEquivalent = "\r"

    for view in [urlStackView, errorMessageLabel, authLabel, box, cancelButton, openButton] {
      mainView.addSubview(view)
    }
    urlStackView.size(height: 24).padding(.top(margin), .horizontal(margin))
    errorMessageLabel.spacing(.top(4), to: urlStackView)
      .padding(.leading(margin), .trailing(greaterThan: margin))
    authLabel.spacing(.top(sectionSpacing), to: urlStackView)
      .padding(.leading(sectionSpacing), .trailing(greaterThan: sectionSpacing))
    box.spacing(.top(8), to: authLabel).padding(.horizontal(sectionSpacing))
    openButton.spacing(.top(sectionSpacing), to: box).padding(.trailing(margin), .bottom(margin))
    cancelButton.spacing(.trailing(8), to: openButton).padding(.leading(greaterThan: margin))
      .alignBaseline(with: openButton)

    // Loading overlay
    loadingMediaProgressIndicator.translatesAutoresizingMaskIntoConstraints = false
    loadingMediaProgressIndicator.style = .spinning
    loadingMediaProgressIndicator.isIndeterminate = true
    let loadingLabel = ui.label("loading", font: .systemFont(ofSize: 16), canCompress: false)
    let stopButton = ui.button("stop_loading", target: self, action: #selector(stopLoadingBtnAction(_:)))

    for view in [loadingMediaProgressIndicator, loadingLabel, stopButton] {
      overlayView.addSubview(view)
    }
    loadingMediaProgressIndicator.center()
    loadingLabel.spacing(.top(8), to: loadingMediaProgressIndicator).center(.x)
    stopButton.padding(.trailing(margin), .bottom(margin))
    loadingMediaProgressIndicator.startAnimation(self)
  }

  func showLoadingScreen(playerCore: PlayerCore) {
    overlayView.isHidden = false
    // Must not leave the focus in the username or password text fields.
    window?.makeFirstResponder(nil)
    self.playerCore = playerCore
    loadingURL = playerCore.info.currentURL?.absoluteString
    if #available(macOS 14, *) {
      NSApp.activate()
    } else {
      NSApp.activate(ignoringOtherApps: true)
    }
    showWindow(self)
  }

  func failedToLoadURL() {
    guard window?.isVisible == true else { return }
    urlField.stringValue = loadingURL ?? ""
    urlStackView.setVisibilityPriority(.notVisible, for: httpPrefixTextField)
    errorMessageLabel.stringValue = failedToOpenURLMessage
    errorMessageLabel.isHidden = false
    overlayView.isHidden = true
    urlField.textColor = .systemRed
  }

  func resetWindowState() {
    urlField.stringValue = ""
    urlField.textColor = .labelColor
    usernameField.stringValue = ""
    passwordField.stringValue = ""
    errorMessageLabel.stringValue = invalidURLMessage
    errorMessageLabel.isHidden = true
    rememberPasswordCheckBox.state = .off
    urlStackView.setVisibilityPriority(.notVisible, for: httpPrefixTextField)
    window?.makeFirstResponder(urlField)
    overlayView.isHidden = true
    playerCore = nil
    loadingURL = nil
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard let playerCore else { return true }
    playerCore.stop()
    return true
  }

  func windowWillClose(_ notification: Notification) {
    playerCore = nil
    overlayView.isHidden = true
  }

  override func cancelOperation(_ sender: Any?) {
    window?.close()
  }

  @objc func cancelBtnAction(_ sender: Any) {
    window?.close()
  }

  @objc func stopLoadingBtnAction(_ sender: Any) {
    guard let playerCore else { return }
    playerCore.stop()
    overlayView.isHidden = true
  }

  @objc func openBtnAction(_ sender: Any) {
    if let url = getURL().url {
      if rememberPasswordCheckBox.state == .on,
         let host = url.host,
         !usernameField.stringValue.isEmpty {
        try? KeychainAccess.write(username: usernameField.stringValue,
                                  password: passwordField.stringValue,
                                  forService: .httpAuth,
                                  server: host,
                                  port: url.port)
      }
      overlayView.isHidden = false
      // Must not leave the focus in the username or password text fields.
      window?.makeFirstResponder(nil)
      playerCore = PlayerCore.activeOrNewForMenuAction(isAlternative: isAlternativeAction)
      playerCore!.openURL(url)
    } else {
      Utility.showAlert("wrong_url_format")
    }
  }

  private func getURL() -> (url: URL?, hasScheme: Bool) {
    guard !urlField.stringValue.isEmpty else { return (nil, false) }
    let username = usernameField.stringValue
    let password = passwordField.stringValue
    let trimmedUrlString = urlField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    // For apps built with Xcode 15 or later the behavior of the URL initializer has changed when
    // running under macOS Sonoma or later. The behavior now matches URLComponents and will
    // automatically percent encode characters. Must not apply percent encoding to the string
    // passed to the URL initializer if the new behavior is active.
    var performPercentEncoding = true
#if compiler(>=5.9)
    if #available(macOS 14, *) {
      performPercentEncoding = false
    }
#endif
    var pstr = trimmedUrlString
    if performPercentEncoding {
      guard let urlValue = trimmedUrlString.addingPercentEncoding(withAllowedCharacters: .urlAllowed) else {
        return (nil, false)
      }
      pstr = urlValue
    }
    var hasScheme = true
    if let url = URL(string: pstr), url.scheme == nil {
      pstr = "http://" + pstr
      hasScheme = false
    }
    guard let nsurl = NSURL(string: pstr)?.standardized, let urlComponents = NSURLComponents(url: nsurl, resolvingAgainstBaseURL: false) else { return (nil, false) }
    if !username.isEmpty {
      urlComponents.user = username
      if !password.isEmpty {
        urlComponents.password = password
      }
    }
    return (urlComponents.url, hasScheme)
  }

  // NSControlTextEditingDelegate

  func controlTextDidChange(_ obj: Notification) {
    if let textView = obj.userInfo?["NSFieldEditor"] as? NSTextView, let str = textView.textStorage?.string, str.isEmpty {
      errorMessageLabel.stringValue = invalidURLMessage
      errorMessageLabel.isHidden = true
      urlField.textColor = .labelColor
      urlStackView.setVisibilityPriority(.notVisible, for: httpPrefixTextField)
      openButton.isEnabled = true
      return
    }
    let (url, hasScheme) = getURL()
    if let url, let host = url.host {
      errorMessageLabel.isHidden = true
      urlField.textColor = .labelColor
      openButton.isEnabled = true
      if hasScheme {
        urlStackView.setVisibilityPriority(.notVisible, for: httpPrefixTextField)
      } else {
        urlStackView.setVisibilityPriority(.mustHold, for: httpPrefixTextField)
      }
      // find saved password
      if let (username, password) = try? KeychainAccess.read(username: nil, forService: .httpAuth, server: host, port: url.port) {
        usernameField.stringValue = username
        passwordField.stringValue = password
      } else {
        usernameField.stringValue = ""
        passwordField.stringValue = ""
      }
    } else {
      urlField.textColor = .systemRed
      errorMessageLabel.stringValue = invalidURLMessage
      errorMessageLabel.isHidden = false
      urlStackView.setVisibilityPriority(.notVisible, for: httpPrefixTextField)
      openButton.isEnabled = false
    }
  }

}
