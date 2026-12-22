//
//  PrefPluginPermissionView.swift
//  iina
//
//  Created by Collider LI on 17/9/2018.
//  Copyright © 2018 lhc. All rights reserved.
//

import Cocoa

class PrefPluginPermissionView: NSViewController {
  var name: String
  var desc: String
  var isDangerous: Bool

  private let box = NSBox()
  private let nameLabel = NSTextField(labelWithString: "")
  private let descLabel = NSTextField(wrappingLabelWithString: "")
  private let cautionImage = NSImageView(image: .sf("exclamationmark.triangle.fill")!)

  init(name: String, desc: String, isDangerous: Bool) {
    self.name = name
    self.desc = desc
    self.isDangerous = isDangerous
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func loadView() {
    box.boxType = .custom
    box.titlePosition = .noTitle
    box.contentViewMargins = .zero
    box.cornerRadius = 4
    box.borderColor = .tertiaryLabelColor
    box.fillColor = NSColor.alternatingContentBackgroundColors[1]
    box.translatesAutoresizingMaskIntoConstraints = false

    nameLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize(for: .small))
    nameLabel.controlSize = .small
    nameLabel.lineBreakMode = .byClipping

    descLabel.font = .systemFont(ofSize: NSFont.systemFontSize(for: .small))
    descLabel.controlSize = .small
    descLabel.textColor = .secondaryLabelColor
    descLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    cautionImage.imageScaling = .scaleProportionallyDown
    var symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 16, weight: .regular)
      .applying(.init(paletteColors: [.white, .systemRed]))
    if #available(macOS 26, *) {
      symbolConfiguration = symbolConfiguration.applying(.init(colorRenderingMode: .gradient))
    }
    cautionImage.symbolConfiguration = symbolConfiguration

    let contentView = box.contentView!
    for view in [nameLabel, descLabel, cautionImage] {
      view.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(view)
    }
    nameLabel.padding(.top(6), .leading(8), .trailing(greaterThan: 8))
    descLabel.spacing(.top(4), to: nameLabel).padding(.horizontal(8), .bottom(6))
    cautionImage.padding(.top(4), .trailing(8)).size(width: 21, height: 17)

    view = box
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    nameLabel.stringValue = name
    descLabel.stringValue = desc
    cautionImage.isHidden = !isDangerous
    if isDangerous {
      box.fillColor = NSColor.systemRed.withAlphaComponent(0.3)
    }
  }
}
