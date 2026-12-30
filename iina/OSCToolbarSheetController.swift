//
//  OSCToolbarSheetController.swift
//  iina
//
//  Created by Collider LI on 4/2/2018.
//  Copyright © 2018 lhc. All rights reserved.
//

import Cocoa

fileprivate let ui = UIHelper(scope: "osc_toolbar")
fileprivate let contentWidth: CGFloat = 425
fileprivate let availableItemsWidth: CGFloat = 240
fileprivate let margin: CGFloat = 20

extension NSPasteboard.PasteboardType {
  static let iinaOSCAvailableToolbarButtonType = NSPasteboard.PasteboardType("com.collider.iina.iinaOSCAvailableToolbarButtonType")
  static let iinaOSCCurrentToolbarButtonType = NSPasteboard.PasteboardType("com.collider.iina.iinaOSCCurrentToolbarButtonType")
}

class OSCToolbarSheetController: NSWindowController, PrefOSCToolbarCurrentItemsViewDelegate {
  var currentButtonTypes: [Preference.ToolBarButton] = []
  private var itemViewControllers: [PrefOSCToolbarDraggingItemViewController] = []

  let availableItemsView = PrefOSCToolbarAvailableItemsView()
  let currentItemsView = PrefOSCToolbarCurrentItemsView()

  init() {
    let window = NSWindow(
      contentRect: .zero,
      styleMask: [.titled, .closable, .fullSizeContentView],
      backing: .buffered,
      defer: true
    )
    window.isReleasedWhenClosed = false
    window.allowsToolTipsWhenApplicationIsInactive = false
    super.init(window: window)
    setUpViews(in: window.contentView!)
    setUpItems()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func setUpViews(in contentView: NSView) {
    // Current items
    let currentLabel = ui.label("current_items", canCompress: false)
    let currentHint = ui.label("current_items_hint", wrapping: true, isSmall: true, isSecondary: true, canCompress: false)
    let availableLabel = ui.label("available_items", canCompress: false)
    let availableHint = ui.label("available_items_hint", wrapping: true, isSmall: true, isSecondary: true, canCompress: false)

    currentItemsView.translatesAutoresizingMaskIntoConstraints = false
    currentItemsView.orientation = .horizontal
    currentItemsView.alignment = .centerY
    currentItemsView.spacing = 0

    let box = NSBox()
    box.translatesAutoresizingMaskIntoConstraints = false
    box.titlePosition = .noTitle
    box.contentViewMargins = .zero
    box.contentView!.addSubview(currentItemsView)
    currentItemsView.padding(.vertical).center(.x)
    NSLayoutConstraint.activate([
      currentItemsView.widthAnchor.constraint(equalTo: currentItemsView.heightAnchor, multiplier: 5),
      box.heightAnchor.constraint(greaterThanOrEqualToConstant: 16),
      box.widthAnchor.constraint(equalTo: box.heightAnchor, multiplier: 5),
    ])

    // Available items
    availableItemsView.translatesAutoresizingMaskIntoConstraints = false
    availableItemsView.orientation = .vertical
    availableItemsView.alignment = .leading
    availableItemsView.spacing = 4

    // Buttons
    let restoreButton = ui.button("restore_default", target: self, action: #selector(restoreDefaultButtonAction(_:)))
    let cancelButton = UIHelper.shared.button("general.cancel", target: self, action: #selector(cancelButtonAction(_:)))
    cancelButton.keyEquivalent = "\u{1b}"
    let doneButton = UIHelper.shared.button("general.done", target: self, action: #selector(okButtonAction(_:)))
    doneButton.keyEquivalent = "\r"

    for view in [currentLabel, currentHint, box, availableLabel, availableHint, availableItemsView,
                 restoreButton, cancelButton, doneButton] {
      contentView.addSubview(view)
    }

    contentView.widthAnchor.constraint(equalToConstant: contentWidth).isActive = true

    currentLabel.padding(.top(margin), .leading(margin), .trailing(greaterThan: margin))
    currentHint.spacing(.top(4), to: currentLabel).padding(.horizontal(margin))
    box.spacing(.top(10), to: currentHint).padding(.horizontal(greaterThan: 0)).center(.x)
    availableLabel.spacing(.top(margin), to: box).padding(.leading(margin), .trailing(greaterThan: margin))
    availableHint.spacing(.top(4), to: availableLabel).padding(.horizontal(margin))
    availableItemsView.spacing(.top(10), to: availableHint).size(width: availableItemsWidth).center(.x)

    restoreButton.spacing(.top(margin), to: availableItemsView).padding(.leading(margin), .bottom(margin))
    cancelButton.spacing(.top(margin), to: availableItemsView).spacing(.leading(greaterThan: 8), to: restoreButton)
      .padding(.bottom(margin)).alignBaseline(with: restoreButton)
    doneButton.spacing(.top(margin), to: availableItemsView).spacing(.leading(12), to: cancelButton)
      .padding(.trailing(margin), .bottom(margin)).alignBaseline(with: cancelButton)
  }

  private func setUpItems() {
    currentItemsView.registerForDraggedTypes([.iinaOSCAvailableToolbarButtonType, .iinaOSCCurrentToolbarButtonType])
    currentItemsView.currentItemsViewDelegate = self
    currentItemsView.initItems(fromItems: Preference.oscToolbarButtons)

    var allButtonTypes: [Preference.ToolBarButton] = [.settings, .playlist, .pip, .fullScreen, .musicMode, .subTrack, .screenshot, .plugins]
    if #available(macOS 13, *) {
      allButtonTypes.append(.liveText)
    }
    for type in allButtonTypes {
      let itemViewController = PrefOSCToolbarDraggingItemViewController(buttonType: type)
      itemViewController.availableItemsView = availableItemsView
      itemViewControllers.append(itemViewController)
      itemViewController.view.translatesAutoresizingMaskIntoConstraints = false
      availableItemsView.addView(itemViewController.view, in: .top)
      itemViewController.view.widthAnchor.constraint(equalTo: availableItemsView.widthAnchor).isActive = true
    }
  }

  func currentItemsView(_ view: PrefOSCToolbarCurrentItemsView, updatedItems items: [Preference.ToolBarButton]) {
    currentButtonTypes = items
  }

  @objc func okButtonAction(_ sender: Any) {
    window!.sheetParent!.endSheet(window!, returnCode: .OK)
  }

  @objc func cancelButtonAction(_ sender: Any) {
    window!.sheetParent!.endSheet(window!, returnCode: .cancel)
  }

  @objc func restoreDefaultButtonAction(_ sender: Any) {
    currentButtonTypes = (Preference.defaultPreference[.controlBarToolbarButtons] as! [Int]).compactMap(Preference.ToolBarButton.init(rawValue:))
    currentItemsView.initItems(fromItems: currentButtonTypes)
  }
}


class PrefOSCToolbarCurrentItem: NSButton, NSPasteboardWriting {

  var currentItemsView: PrefOSCToolbarCurrentItemsView
  var buttonType: Preference.ToolBarButton

  init(buttonType: Preference.ToolBarButton, superView: PrefOSCToolbarCurrentItemsView) {
    self.buttonType = buttonType
    self.currentItemsView = superView
    super.init(frame: .zero)

    OSCToolbarButton.setStyle(of: self, buttonType: buttonType)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
    return [.iinaOSCCurrentToolbarButtonType]
  }

  func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
    if type == .iinaOSCCurrentToolbarButtonType {
      return buttonType.rawValue
    }
    return nil
  }

  override func mouseDown(with event: NSEvent) {
    guard let dragItem = OSCToolbarButton.buildDragItem(from: self, pasteboardWriter: self, buttonType: buttonType) else { return }

    currentItemsView.itemBeingDragged = self
    beginDraggingSession(with: [dragItem], event: event, source: currentItemsView)
  }

}


protocol PrefOSCToolbarCurrentItemsViewDelegate {

  func currentItemsView(_ view: PrefOSCToolbarCurrentItemsView, updatedItems items: [Preference.ToolBarButton])

}


class PrefOSCToolbarCurrentItemsView: NSStackView, NSDraggingSource {

  var currentItemsViewDelegate: PrefOSCToolbarCurrentItemsViewDelegate?

  var itemBeingDragged: PrefOSCToolbarCurrentItem?

  private var items: [Preference.ToolBarButton] = []

  private let placeholderView: NSView = {
    let view = NSView()
    view.translatesAutoresizingMaskIntoConstraints = false
    return view
  }()
  private var dragDestIndex: Int = 0

  func initItems(fromItems items: [Preference.ToolBarButton]) {
    self.items = items
    views.forEach { self.removeView($0) }
    for buttonType in items {
      let button = PrefOSCToolbarCurrentItem(buttonType: buttonType, superView: self)
      self.addView(button, in: .trailing)
    }
  }

  private func updateItems() {
    items = views.compactMap { ($0 as? PrefOSCToolbarCurrentItem)?.buttonType }

    if let delegate = currentItemsViewDelegate {
      delegate.currentItemsView(self, updatedItems: items)
    }
  }

  // Dragging source

  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
    return [.delete, .move]
  }

  func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) {
    if let itemBeingDragged {
      // remove the dragged view and insert a placeholder at its position.
      let index = views.firstIndex(of: itemBeingDragged)!
      removeView(itemBeingDragged)
      Utility.quickConstraints(["H:[v(\(Preference.ToolBarButton.frameSize))]", "V:[v(\(Preference.ToolBarButton.frameSize))]"], ["v": placeholderView])
      insertView(placeholderView, at: index, in: .trailing)
    }
  }

  func draggingSession(_ session: NSDraggingSession, movedTo screenPoint: NSPoint) {
    guard let window else { return }
    let windowPoint = window.convertFromScreen(NSRect(origin: screenPoint, size: .zero)).origin
    let inView = frame.contains(windowPoint)
    session.animatesToStartingPositionsOnCancelOrFail = inView
  }

  func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
    if operation == [] || operation == .delete {
      let diameter = Preference.ToolBarButton.frameSize
      // Do "poof" animation on item remove
      NSAnimationEffect.disappearingItemDefault.show(centeredAt: screenPoint, size: NSSize(width: diameter, height: diameter), completionHandler: {
        self.updateItems()
      })
    }
  }

  // Dragging destination

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    let pboard = sender.draggingPasteboard

    if let _ = pboard.availableType(from: [.iinaOSCAvailableToolbarButtonType]) {
      // dragging available item in:
      // don't accept existing items, don't accept new items when already have 5 icons
      guard let rawButtonType = sender.draggingPasteboard.propertyList(forType: .iinaOSCAvailableToolbarButtonType) as? Int,
        let buttonType = Preference.ToolBarButton(rawValue: rawButtonType),
        !items.contains(buttonType),
        items.count < 5 else {
        return []
      }
      return .copy
    } else if let _ = pboard.availableType(from: [.iinaOSCCurrentToolbarButtonType]) {
      // rearranging current items
      return .move
    }

    return []
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    let pboard = sender.draggingPasteboard

    let isAvailableItem = pboard.availableType(from: [.iinaOSCAvailableToolbarButtonType]) != nil
    let isCurrentItem = pboard.availableType(from: [.iinaOSCCurrentToolbarButtonType]) != nil
    guard isAvailableItem || isCurrentItem else { return [] }

    if isAvailableItem {
      // dragging available item in:
      // don't accept existing items, don't accept new items when already have 5 icons
      guard let rawButtonType = sender.draggingPasteboard.propertyList(forType: .iinaOSCAvailableToolbarButtonType) as? Int,
        let buttonType = Preference.ToolBarButton(rawValue: rawButtonType),
        !items.contains(buttonType),
        items.count < 5 else {
          return []
      }
    }

    // get the expected drag destination position and index
    let pos = convert(sender.draggingLocation, from: nil)
    let phWidth = Preference.ToolBarButton.frameSize
    let phHeight = phWidth
    var index = views.count - Int(floor((frame.width - pos.x) / phWidth)) - 1
    if index < 0 { index = 0 }
    dragDestIndex = index

    // add placeholder view at expected index
    if views.contains(placeholderView) {
      removeView(placeholderView)
    }
    Utility.quickConstraints(["H:[v(\(phWidth))]", "V:[v(\(phHeight))]"], ["v": placeholderView])
    insertView(placeholderView, at: index, in: .trailing)
    // animate frames
    NSAnimationContext.runAnimationGroup({ context in
      context.duration = 0.25
      context.allowsImplicitAnimation = true
      self.layoutSubtreeIfNeeded()
    }, completionHandler: nil)

    return isAvailableItem ? .copy : .move
  }

  override func draggingEnded(_ sender: NSDraggingInfo) {
    // remove the placeholder view
    if views.contains(placeholderView) {
      removeView(placeholderView)
    }
    itemBeingDragged = nil
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let pboard = sender.draggingPasteboard

    if views.contains(placeholderView) {
      removeView(placeholderView)
    }

    if let _ = pboard.availableType(from: [.iinaOSCAvailableToolbarButtonType]) {
      // dragging available item in; don't accept existing items
      if let rawButtonType = sender.draggingPasteboard.propertyList(forType: .iinaOSCAvailableToolbarButtonType) as? Int,
          let buttonType = Preference.ToolBarButton(rawValue: rawButtonType),
          items.count < 5,
          dragDestIndex >= 0,
          dragDestIndex <= views.count {
        let item = PrefOSCToolbarCurrentItem(buttonType: buttonType, superView: self)
        insertView(item, at: dragDestIndex, in: .trailing)
        updateItems()
        return true
      }
      return false
    } else if let _ = pboard.availableType(from: [.iinaOSCCurrentToolbarButtonType]) {
      // rearranging current items
      insertView(itemBeingDragged!, at: dragDestIndex, in: .trailing)
      updateItems()
      return true
    }

    return false
  }

}


class PrefOSCToolbarAvailableItemsView: NSStackView, NSDraggingSource {

  func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
    return .copy
  }

}
