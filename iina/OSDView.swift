//
//  OSDView.swift
//  iina
//
//  Created by Hechen Li on 2026-05-27.
//  Copyright © 2026 lhc. All rights reserved.
//

import Mustache

class OSDView: TranslucentView {
  var stackView: NSStackView
  var iconView: NSImageView
  var titleStack: NSStackView
  var label: NSTextField
  var secondaryLabel: NSTextField
  var progressBar: FixedProgressBar

  weak var mainWindow: MainWindowController!

  private var accessoryView: NSView?
  private lazy var trailingSidebarConstraint = trailingAnchor.constraint(
    lessThanOrEqualTo: mainWindow.sidebars.trailing.view.leadingAnchor, constant: -8)

  init(mainWindow: MainWindowController) {
    self.mainWindow = mainWindow

    self.stackView = NSStackView()
    stackView.translatesAutoresizingMaskIntoConstraints = false
    stackView.orientation = .vertical
    stackView.alignment = .leading
    stackView.spacing = 0

    self.iconView = NSImageView()

    self.label = NSTextField(labelWithString: "")
    label.translatesAutoresizingMaskIntoConstraints = false
    label.setContentCompressionResistancePriority(.init(499), for: .horizontal)

    self.titleStack = NSStackView(views: [iconView, label])
    titleStack.orientation = .horizontal
    titleStack.spacing = 6
    titleStack.alignment = .centerY

    self.secondaryLabel = NSTextField(labelWithString: "")
    secondaryLabel.lineBreakMode = .byTruncatingMiddle
    secondaryLabel.translatesAutoresizingMaskIntoConstraints = false
    secondaryLabel.textColor = .secondaryLabelColor
    secondaryLabel.setContentCompressionResistancePriority(.init(499), for: .horizontal)

    self.progressBar = FixedProgressBar()
    progressBar.translatesAutoresizingMaskIntoConstraints = false
    progressBar.heightAnchor.constraint(equalToConstant: 12).isActive = true
    progressBar.setContentHuggingPriority(.defaultHigh, for: .horizontal)

    super.init(liquidGlassCornerRadius: 16, vevCornerRadius: 10, padding: (16, 8))

    stackView.addArrangedSubview(titleStack)
    stackView.addArrangedSubview(secondaryLabel)
    stackView.addArrangedSubview(progressBar)
    setContent(stackView)
  }
  
  @MainActor required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func updateViews(fromMessage message: OSDMessage, player: PlayerCore) {
    let textSize = CGFloat(Preference.float(for: .osdTextSize))
    let iconSize = textSize * 0.8
    let smallTextSize = (textSize * 0.9).clamped(to: 11...25)
    let secondaryTextSize = (textSize * 0.5).clamped(to: 11...25)

    // data for mustache rendering
    let duration = player.info.videoDuration
    let position = player.info.videoPosition
    let osdData: [String: String] = [
      "duration": duration?.stringRepresentation ?? Constants.String.videoTimePlaceholder,
      "preciseDuration": duration?.stringRepresentationWithPrecision(3) ?? Constants.String.videoTimePlaceholder,
      "position": position?.stringRepresentation ?? Constants.String.videoTimePlaceholder,
      "precisePosition": position?.stringRepresentationWithPrecision(3) ?? Constants.String.videoTimePlaceholder,
      "currChapter": (player.mpv.getInt(MPVProperty.chapter) + 1).description,
      "chapterCount": player.info.chapters.count.description
    ]

    label.font = NSFont.monospacedDigitSystemFont(ofSize: textSize, weight: .regular)
    secondaryLabel.font = NSFont.monospacedDigitSystemFont(ofSize: secondaryTextSize, weight: .regular)

    // Keep the explanation readable in the narrow space beside the remaining sidebar.
    if case .cannotFitTwoSidebars = message {
      trailingSidebarConstraint.isActive = true
      label.lineBreakMode = .byWordWrapping
    } else {
      trailingSidebarConstraint.isActive = false
      label.lineBreakMode = .byTruncatingMiddle
    }

    let (osdString, osdType) = message.titleAndType()
    let renderedLabel = OSDView.renderTemplate(osdString, with: osdData)
    if let attrString = message.attributedTitle(renderedLabel, fontSize: textSize, smallFontSize: smallTextSize) {
      label.attributedStringValue = attrString
    } else {
      label.attributedStringValue = NSAttributedString(string: "")
      label.stringValue = renderedLabel
    }

    if let image = message.image(),
       let imageWithConfig = image.withSymbolConfiguration(.init(pointSize: iconSize, weight: .regular)) {
      iconView.image = imageWithConfig
      titleStack.setVisibilityPriority(.mustHold, for: iconView)
    } else {
      titleStack.setVisibilityPriority(.notVisible, for: iconView)
    }

    // Most OSD messages are displayed based on the configured language direction.
    progressBar.userInterfaceLayoutDirection = stackView.userInterfaceLayoutDirection
    secondaryLabel.baseWritingDirection = .natural
    label.baseWritingDirection = .natural

    [secondaryLabel, progressBar].forEach {
      stackView.setVisibilityPriority(.notVisible, for: $0)
    }

    switch osdType {
    case .normal:
      break
    case .withPosition(let value):
      // OSD messages displaying the playback position must always be displayed left to right.
      progressBar.userInterfaceLayoutDirection = .leftToRight
      label.baseWritingDirection = .leftToRight
      fallthrough
    case .withProgress(let value):
      stackView.setVisibilityPriority(.mustHold, for: progressBar)
      progressBar.doubleValue = value
    case .withLeftToRightText(let text):
      // OSD messages displaying the playback position must always be displayed left to right.
      secondaryLabel.baseWritingDirection = .leftToRight
      fallthrough
    case .withText(let text):
      stackView.setVisibilityPriority(.mustHold, for: secondaryLabel)
      secondaryLabel.stringValue = OSDView.renderTemplate(text, with: osdData)
    }
  }


  /// Render a Mustache template for the OSD, degrading gracefully instead of crashing.
  ///
  /// OSD template strings are not all trusted: `OSDMessage.fileStart` passes the raw media
  /// filename as the template, so a file named e.g. `movie {{.mp4` or `{{#x}}.mkv` yields an
  /// invalid Mustache template. The old `try! (try! Template(string:)).render(_:)` trapped on
  /// such input, crashing the app on open. Here a parse or render failure falls back to the
  /// literal string, so a pathological filename is simply shown verbatim.
  static func renderTemplate(_ string: String, with data: [String: String]) -> String {
    do {
      return try Template(string: string).render(data)
    } catch {
      Logger.log("Failed to render OSD template, showing it verbatim: \(error)", level: .warning)
      return string
    }
  }

  func addAccessoryView(_ view: NSView) {
    removeAccessoryView()
    stackView.addArrangedSubview(view)
    view.widthAnchor.constraint(greaterThanOrEqualToConstant: 240).isActive = true
    accessoryView = view
  }

  func removeAccessoryView() {
    guard let accessoryView else { return }
    if stackView.subviews.contains(accessoryView) {
      stackView.removeArrangedSubview(accessoryView)
      accessoryView.removeFromSuperview()
    }
  }
}
