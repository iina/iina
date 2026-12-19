//
//  PrefOSCToolbarDraggingItemViewController.swift
//  iina
//
//  Created by Collider LI on 4/2/2018.
//  Copyright © 2018 lhc. All rights reserved.
//

import Cocoa

class PrefOSCToolbarDraggingItemViewController: NSViewController, NSPasteboardWriting {

  var availableItemsView: PrefOSCToolbarAvailableItemsView?
  var buttonType: Preference.ToolBarButton

  private let toolbarButton = NSButton()
  private let descriptionLabel = NSTextField(labelWithString: "")

  init(buttonType: Preference.ToolBarButton) {
    self.buttonType = buttonType
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func loadView() {
    let box = NSBox()
    box.translatesAutoresizingMaskIntoConstraints = false
    box.titlePosition = .noTitle

    toolbarButton.translatesAutoresizingMaskIntoConstraints = false
    toolbarButton.isEnabled = false

    descriptionLabel.translatesAutoresizingMaskIntoConstraints = false
    descriptionLabel.lineBreakMode = .byClipping

    let contentView = box.contentView!
    contentView.addSubview(toolbarButton)
    contentView.addSubview(descriptionLabel)
    toolbarButton.padding(.top(1), .bottom(1), .leading(4), from: box)
    descriptionLabel.spacing(.leading(2), to: toolbarButton).padding(.trailing).center(.y, with: toolbarButton)

    // TODO: Maybe not necessary; test on older macOS and decide whether to remove this
    let container = NSView()
    container.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(box)
    box.padding(.all)
    view = container
  }

  override func viewDidLoad() {
    super.viewDidLoad()

    OSCToolbarButton.setStyle(of: toolbarButton, buttonType: buttonType)
    // Button is actually disabled so that its mouseDown goes to its superview instead. But don't gray it out.
    (toolbarButton.cell! as! NSButtonCell).imageDimsWhenDisabled = false

    descriptionLabel.stringValue = buttonType.localizedDescription()
  }

  func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
    return [.iinaOSCAvailableToolbarButtonType]
  }

  func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
    if type == .iinaOSCAvailableToolbarButtonType {
      return buttonType.rawValue
    }
    return nil
  }

  override func mouseDown(with event: NSEvent) {
    guard let availableItemsView else { return }

    guard let dragItem = OSCToolbarButton.buildDragItem(from: toolbarButton, pasteboardWriter: self, buttonType: buttonType) else { return }
    view.beginDraggingSession(with: [dragItem], event: event, source: availableItemsView)
  }

}
