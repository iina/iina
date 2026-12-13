//
//  HoverSelectTableView.swift
//  iina
//
//  Created by Yuze Jiang on 2026/12/7.
//  Copyright © 2026 lhc. All rights reserved.
//

import Cocoa

/// A table view that selects the row under the mouse cursor, so the hovered row is highlighted.
class HoverSelectTableView: NSTableView {
  private var hoverTrackingArea: NSTrackingArea?

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let hoverTrackingArea {
      removeTrackingArea(hoverTrackingArea)
    }
    let area = NSTrackingArea(rect: .zero,
                              options: [.activeInKeyWindow, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
                              owner: self, userInfo: nil)
    addTrackingArea(area)
    hoverTrackingArea = area
  }

  override func mouseEntered(with event: NSEvent) {
    super.mouseEntered(with: event)
    selectRowIfMouseMoved(event)
  }

  override func mouseMoved(with event: NSEvent) {
    super.mouseMoved(with: event)
    selectRowIfMouseMoved(event)
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    lastMouseLocation = nil
    deselectAll(nil)
  }

  private var lastMouseLocation: NSPoint?

  /// When the table scrolls for another reason (e.g. keyboard navigation), AppKit can send `mouseEntered` and
  /// `mouseMoved` even though the cursor did not move. Ignore those, so the keyboard selection is not replaced by
  /// whichever row happens to scroll under the cursor.
  private func selectRowIfMouseMoved(_ event: NSEvent) {
    guard event.locationInWindow != lastMouseLocation else { return }
    lastMouseLocation = event.locationInWindow
    selectRow(under: event)
  }

  override func scrollWheel(with event: NSEvent) {
    super.scrollWheel(with: event)
    selectRow(under: event)
  }

  private func selectRow(under event: NSEvent) {
    let row = self.row(at: convert(event.locationInWindow, from: nil))
    guard row >= 0, row != selectedRow,
          delegate?.tableView?(self, shouldSelectRow: row) ?? true else { return }
    selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
  }
}
