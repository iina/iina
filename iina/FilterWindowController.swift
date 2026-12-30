//
//  FilterWindowController.swift
//  iina
//
//  Created by lhc on 25/12/2016.
//  Copyright © 2016 lhc. All rights reserved.
//

import Cocoa

fileprivate let ui = UIHelper(scope: "filter")
fileprivate let sheetMargin: CGFloat = 12
fileprivate let barSymbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)

fileprivate extension NSUserInterfaceItemIdentifier {
  static let savedFilter = NSUserInterfaceItemIdentifier("SavedFilter")
  static let preset = NSUserInterfaceItemIdentifier("Preset")
}

fileprivate func makeLabelCell(alignment: NSTextAlignment = .natural, leading: CGFloat = 0, trailing: CGFloat = 0) -> NSTableCellView {
  let cell = NSTableCellView()
  let label = NSTextField(labelWithString: "")
  label.translatesAutoresizingMaskIntoConstraints = false
  label.alignment = alignment
  label.lineBreakMode = .byTruncatingTail
  label.bind(.value, to: cell, withKeyPath: "objectValue")
  cell.addSubview(label)
  cell.textField = label
  label.padding(.leading(leading), .trailing(trailing)).center(.y)
  return cell
}

class FilterWindowController: NSWindowController, NSWindowDelegate {

  private let splitView = NSSplitView()
  private let currentFiltersTableView = NSTableView()
  private let savedFiltersTableView = NSTableView()
  private lazy var removeButton = makeImageButton(.sf("minus", withConfiguration: barSymbolConfiguration)!, action: #selector(removeFilterAction(_:)))
  private lazy var saveButton = makeImageButton(.sf("bookmark", withConfiguration: barSymbolConfiguration)!, action: #selector(saveFilterAction(_:)))

  private let filterSheetTitleLabel = ui.label("save_filter", font: .boldSystemFont(ofSize: NSFont.systemFontSize),
                                                canCompress: false)
  private lazy var filterSheetConfirmButton = ui.button("add", target: self, action: #selector(confirmFilterSheetAction(_:)))
  private let filterNameTextField = NSTextField()
  private let filterStringTextField = NSTextField()
  private let keyRecordView = KeyRecordView()
  private let keyRecordViewLabel = NSTextField(labelWithString: "")

  lazy var newFilterSheet: NSWindow = {
    let sheet = CommonWindow(contentRect: .zero,
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: true)
    sheet.contentViewController = NewFilterSheetViewController(filterWindow: self)
    sheet.contentMinSize = NSSize(width: 450, height: 200)
    sheet.setFrameAutosaveName("NewFilterWindow")
    return sheet
  }()

  private lazy var filterSheet: NSWindow = {
    let sheet = CommonWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 0),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable],
                             backing: .buffered, defer: true)
    let contentView = sheet.contentView!

    let description = ui.label("save_description", wrapping: true, canCompress: false)
    description.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    for field in [filterNameTextField, filterStringTextField] {
      field.usesSingleLineMode = true
      field.cell?.isScrollable = true
    }

    keyRecordView.translatesAutoresizingMaskIntoConstraints = false
    keyRecordViewLabel.translatesAutoresizingMaskIntoConstraints = false
    keyRecordView.addSubview(keyRecordViewLabel)
    keyRecordViewLabel.center()
    keyRecordView.size(height: 48)

    let views: [(NSView, CGFloat)] = [
      (filterSheetTitleLabel, sheetMargin),
      (description, 4),
      (ui.label("name", isSmall: true, canCompress: false), 8),
      (filterNameTextField, 4),
      (ui.label("filter_string", isSmall: true, canCompress: false), 8),
      (filterStringTextField, 4),
      (ui.label("shortcut_key", isSmall: true, canCompress: false), 8),
      (keyRecordView, 4),
    ]
    var previousView: NSView?
    for (view, spacing) in views {
      view.translatesAutoresizingMaskIntoConstraints = false
      contentView.addSubview(view)
      if let previousView {
        view.spacing(.top(spacing), to: previousView)
      } else {
        view.padding(.top(spacing))
      }
      view.padding(.horizontal(sheetMargin))
      previousView = view
    }

    let cancelButton = UIHelper.shared.button("general.cancel", target: self, action: #selector(cancelFilterSheetAction(_:)))
    cancelButton.keyEquivalent = "\u{1b}"
    filterSheetConfirmButton.keyEquivalent = "\r"
    contentView.addSubview(cancelButton)
    contentView.addSubview(filterSheetConfirmButton)
    filterSheetConfirmButton.spacing(.top(8), to: keyRecordView).padding(.trailing(sheetMargin), .bottom(sheetMargin))
    cancelButton.spacing(.trailing(12), to: filterSheetConfirmButton).padding(.leading(greaterThan: sheetMargin))
      .alignBaseline(with: filterSheetConfirmButton)

    sheet.setFrameAutosaveName("FilterSheet")
    return sheet
  }()

  var filterType: String!

  var filters: [MPVFilter] = []
  var savedFilters: [SavedFilter] = []
  private var filterIsSaved: [Bool] = []

  private var editingSavedFilter: SavedFilter?

  init(filterType: String, autosaveName: String) {
    self.filterType = filterType
    super.init(window: nil)
    window = makeWindow()
    self.windowFrameAutosaveName = autosaveName
    setUpWindow()
    Logger.log("Init \(windowFrameAutosaveName)", level: .verbose)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  // MARK: - Views

  private func makeWindow() -> NSWindow {
    let window = CommonWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 400),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: true)
    window.minSize = NSSize(width: 240, height: 300)

    splitView.translatesAutoresizingMaskIntoConstraints = false
    splitView.dividerStyle = .thin
    splitView.addArrangedSubview(makeCurrentFiltersView())
    splitView.addArrangedSubview(makeSavedFiltersView())
    // Vertical resize will only resize top view
    splitView.setHoldingPriority(.init(300), forSubviewAt: 1)
    window.contentView!.addSubview(splitView)
    splitView.padding(.all)

    window.center()
    return window
  }

  private func makeCurrentFiltersView() -> NSView {
    let view = NSView()
    let tableView = currentFiltersTableView
    tableView.style = .fullWidth
    tableView.intercellSpacing = NSSize(width: 3, height: 2)
    tableView.usesAlternatingRowBackgroundColors = true
    tableView.allowsColumnReordering = false
    tableView.focusRingType = .none
    let keyColumn = NSTableColumn(identifier: .key)
    keyColumn.title = "#"
    keyColumn.width = 40
    keyColumn.resizingMask = []
    let valueColumn = NSTableColumn(identifier: .value)
    valueColumn.title = ui.localized("active_filters")
    valueColumn.minWidth = 40
    tableView.addTableColumn(keyColumn)
    tableView.addTableColumn(valueColumn)
    tableView.dataSource = self
    tableView.delegate = self

    let scrollView = NSScrollView()
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.documentView = tableView
    view.addSubview(scrollView)
    scrollView.padding(.top, .horizontal)

    let separator = NSBox()
    separator.translatesAutoresizingMaskIntoConstraints = false
    separator.boxType = .separator
    view.addSubview(separator)
    separator.padding(.horizontal).spacing(.top, to: scrollView)
    scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 40).isActive = true

    let box = NSBox()
    box.translatesAutoresizingMaskIntoConstraints = false
    box.boxType = .custom
    box.titlePosition = .noTitle
    box.contentViewMargins = .zero
    box.borderWidth = 0
    box.fillColor = .controlBackgroundColor
    let addButton = makeImageButton(.sf("plus", withConfiguration: barSymbolConfiguration)!, action: #selector(addFilterAction(_:)))
    saveButton.toolTip = ui.localized("save")
    box.contentView!.addSubview(addButton)
    box.contentView!.addSubview(removeButton)
    box.contentView!.addSubview(saveButton)
    let buttonSize: CGFloat = 24
    addButton.size(width: buttonSize, height: buttonSize).padding(.leading(2)).center(.y)
    removeButton.size(width: buttonSize, height: buttonSize).spacing(.leading, to: addButton).center(.y)
    saveButton.size(width: buttonSize, height: buttonSize).spacing(.leading, to: removeButton).center(.y)
    view.addSubview(box)
    box.size(height: 28).padding(.horizontal, .bottom).spacing(.top, to: separator)
    return view
  }

  private func makeSavedFiltersView() -> NSView {
    let view = NSView()
    let tableView = savedFiltersTableView
    tableView.style = .fullWidth
    tableView.intercellSpacing = NSSize(width: 3, height: 2)
    tableView.usesAlternatingRowBackgroundColors = true
    tableView.rowHeight = 42
    let column = NSTableColumn(identifier: .savedFilter)
    column.title = ui.localized("saved_filters")
    tableView.addTableColumn(column)
    tableView.dataSource = self
    tableView.delegate = self

    let scrollView = NSScrollView()
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.documentView = tableView
    view.addSubview(scrollView)
    scrollView.padding(.all)
    scrollView.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true
    return view
  }

  private func makeImageButton(_ image: NSImage, action: Selector) -> NSButton {
    let button = NSButton(image: image, target: self, action: action)
    button.translatesAutoresizingMaskIntoConstraints = false
    button.isBordered = false
    return button
  }

  // MARK: - Table cells

  private func makeFilterStringCell() -> NSTableCellView {
    let cell = NSTableCellView()
    let textField = NSTextField()
    textField.translatesAutoresizingMaskIntoConstraints = false
    textField.isBezeled = false
    textField.drawsBackground = false
    textField.lineBreakMode = .byTruncatingTail
    textField.bind(.value, to: cell, withKeyPath: "objectValue")
    cell.addSubview(textField)
    cell.textField = textField
    textField.padding(.horizontal(2)).center(.y)
    return cell
  }

  private func makeSavedFilterCell() -> NSTableCellView {
    let cell = NSTableCellView()

    let checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleSavedFilterAction(_:)))
    checkbox.translatesAutoresizingMaskIntoConstraints = false
    checkbox.imagePosition = .imageOnly
    checkbox.bind(.value, to: cell, withKeyPath: "objectValue.isEnabled")

    let nameLabel = NSTextField(labelWithString: "")
    nameLabel.translatesAutoresizingMaskIntoConstraints = false
    nameLabel.lineBreakMode = .byTruncatingTail
    nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    nameLabel.bind(.value, to: cell, withKeyPath: "objectValue.name")

    let filterStringLabel = NSTextField(labelWithString: "")
    filterStringLabel.translatesAutoresizingMaskIntoConstraints = false
    filterStringLabel.textColor = .secondaryLabelColor
    filterStringLabel.lineBreakMode = .byTruncatingMiddle
    filterStringLabel.setContentCompressionResistancePriority(.init(748), for: .horizontal)
    filterStringLabel.bind(.value, to: cell, withKeyPath: "objectValue.filterString")

    let shortcutLabel = NSTextField(labelWithString: "")
    shortcutLabel.translatesAutoresizingMaskIntoConstraints = false
    shortcutLabel.textColor = .secondaryLabelColor
    shortcutLabel.font = .monospacedDigitFont(for: .regular)
    shortcutLabel.bind(.value, to: cell, withKeyPath: "objectValue.readableShortCutKey")

    let shortcutIcon = NSImageView(image: .sf("keyboard")!)
    shortcutIcon.translatesAutoresizingMaskIntoConstraints = false
    shortcutIcon.contentTintColor = .secondaryLabelColor

    let editButton = makeImageButton(.sf("slider.horizontal.3")!, action: #selector(editSavedFilterAction(_:)))
    let deleteButton = makeImageButton(.sf("trash")!, action: #selector(deleteSavedFilterAction(_:)))

    for view in [checkbox, nameLabel, filterStringLabel, shortcutIcon, shortcutLabel, editButton, deleteButton] {
      cell.addSubview(view)
    }
    cell.textField = nameLabel
    cell.imageView = shortcutIcon

    checkbox.size(width: 14, height: 14).padding(.leading(8)).center(.y)
    nameLabel.padding(.top(2), .leading(32))
    filterStringLabel.spacing(.top(2), to: nameLabel).padding(.leading(32))
    shortcutIcon.spacing(.leading(greaterThan: 8), to: nameLabel)
      .spacing(.leading(greaterThan: 8), to: filterStringLabel).center(.y)
    shortcutLabel.spacing(.leading(4), to: shortcutIcon).alignBaseline(with: shortcutIcon).size(width: 64)
    editButton.spacing(.leading(8), to: shortcutLabel).center(.y)
    deleteButton.spacing(.leading(8), to: editButton).padding(.trailing(8)).center(.y)
    return cell
  }

  private func setUpWindow() {
    window?.delegate = self

    // title
    window?.title = filterType == MPVProperty.af ? NSLocalizedString("filter.audio_filters", comment: "Audio Filters") : NSLocalizedString("filter.video_filters", comment: "Video Filters")

    window?.contentView?.layoutSubtreeIfNeeded()
    splitView.setPosition(splitView.frame.height - 140, ofDividerAt: 0)

    savedFilters = (Preference.array(for: filterType == MPVProperty.af ? .savedAudioFilters : .savedVideoFilters) ?? []).compactMap(SavedFilter.init(dict:))
    filters = PlayerCore.lastActive.mpv.getFilters(filterType)
    refreshFilterTables()

    keyRecordView.delegate = self

    // Double-click saved filter to edit
    savedFiltersTableView.doubleAction = #selector(self.editSavedFilterAction(_:))

    // notifications
    let notiName: Notification.Name = filterType == MPVProperty.af ? .iinaAFChanged : .iinaVFChanged
    NotificationCenter.default.addObserver(self, selector: #selector(reloadTableInMainThread), name: notiName, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(reloadTable), name: .iinaMainWindowChanged, object: nil)
  }

  @objc
  func reloadTableInMainThread() {
    DispatchQueue.main.async {
      self.reloadTable()
    }
  }

  @objc
  func reloadTable() {
    let pc = PlayerCore.lastActive
    // When IINA is terminating player windows are closed, which causes the iinaMainWindowChanged
    // notification to be posted and that results in the observer established above calling this
    // method. Thus this method may be called after IINA has commanded mpv to shutdown. Once mpv has
    // been told to shutdown mpv APIs must not be called as it can trigger a crash in mpv.
    guard pc.info.state.active else { return }
    filters = pc.mpv.getFilters(filterType)
    refreshFilterTables()
  }

  private func refreshFilterTables() {
    filterIsSaved = [Bool](repeatElement(false, count: filters.count))
    savedFilters.forEach { savedFilter in
      if let asObject = MPVFilter(rawString: savedFilter.filterString),
         let index = filters.firstIndex(of: asObject) {
        savedFilter.isEnabled = true
        filterIsSaved[index] = true
      } else {
        savedFilter.isEnabled = false
      }
    }
    currentFiltersTableView.reloadData()
    savedFiltersTableView.reloadData()
    updateButtonStatus()
  }

  func setFilters() {
    PlayerCore.lastActive.mpv.setFilters(filterType, filters: filters)
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  func addFilter(_ filter: MPVFilter) -> Bool {
    if filterType == MPVProperty.vf {
      guard PlayerCore.lastActive.addVideoFilter(filter) else {
        Utility.showAlert("filter.incorrect", sheetWindow: window)
        return false
      }
    } else {
      guard PlayerCore.lastActive.addAudioFilter(filter) else {
        Utility.showAlert("filter.incorrect", sheetWindow: window)
        return false
      }
    }
    filters.append(filter)
    reloadTable()
    return true
  }

  func saveFilter(_ filter: MPVFilter) {
    showFilterSheet(editing: nil, filterString: filter.stringFormat)
  }

  /// Shows the filter sheet, for editing `savedFilter`, or for saving `filterString` as a new filter when it is `nil`.
  private func showFilterSheet(editing savedFilter: SavedFilter?, filterString: String) {
    editingSavedFilter = savedFilter
    filterSheetTitleLabel.stringValue = ui.localized(savedFilter == nil ? "save_filter" : "edit_filter")
    filterSheetConfirmButton.title = ui.localized(savedFilter == nil ? "add" : "save")
    filterNameTextField.stringValue = savedFilter?.name ?? ""
    filterStringTextField.stringValue = filterString
    keyRecordView.currentKey = savedFilter?.shortcutKey ?? ""
    keyRecordView.currentKeyModifiers = savedFilter?.shortcutKeyModifiers ?? []
    keyRecordViewLabel.attributedStringValue = savedFilter?.readableShortCutKey ?? NSAttributedString(string: "")
    window!.beginSheet(filterSheet)
  }

  private func syncSavedFilter() {
    Preference.set(savedFilters.map { $0.toDict() }, for: filterType == MPVProperty.af ? .savedAudioFilters : .savedVideoFilters)
    UserDefaults.standard.synchronize()
  }

  /// Forms and returns a string representation of the list of configured filters.
  ///
  /// The string returned will contain one line for each filter in the list. If there are no filters configured then the string will be empty. The
  /// string representation returned is intended to be used for developer debugging.
  /// - Returns: String containing the list of configured filters with a prefix indicating the array index of the filter.
  private func filtersAsString() -> String {
    var result = ""
    for (index, filter) in filters.enumerated() {
      if !result.isEmpty {
        result += "\n"
      }
      result += "[\(index)] \(String(reflecting: filter))"
    }
    return result
  }

  // MARK: - Actions

  @objc func addFilterAction(_ sender: Any) {
    window!.beginSheet(newFilterSheet)
  }

  @objc func removeFilterAction(_ sender: Any) {
    let pc = PlayerCore.lastActive
    let selectedRow = currentFiltersTableView.selectedRow
    if selectedRow >= 0 {
      let success: Bool
      if filterType == MPVProperty.vf {
        success = pc.removeVideoFilter(filters[selectedRow], selectedRow)
      } else {
        success = pc.removeAudioFilter(filters[selectedRow], selectedRow)
      }
      if success {
        reloadTable()
        pc.sendOSD(.removeFilter)
        // FIXME: For some reason, after removeFilterAction is called, tableViewSelectionDidChange(_:)
        // for currentFiltersTableView is not called. This is a workaround to ensure
        // tableViewSelectionDidChange(_:) is called.
        currentFiltersTableView.deselectAll(self)
      }
    }
  }

  @objc func saveFilterAction(_ sender: NSButton) {
    guard let filter = filters[at: currentFiltersTableView.selectedRow] else { return }
    saveFilter(filter)
  }

  /// User activates or deactivates previously saved audio or video filter
  /// - Parameter sender: A checkbox in lower portion of filter window
  @objc func toggleSavedFilterAction(_ sender: NSButton) {
    let row = savedFiltersTableView.row(for: sender)
    let savedFilter = savedFilters[row]
    let pc = PlayerCore.lastActive

    // choose appropriate add/remove functions for .af/.vf
    var addFilterFunction: (String) -> Bool
    var removeFilterFunction: (String, Int) -> Bool
    var removeFilterUsingStringFunction: (String) -> Bool
    if filterType == MPVProperty.vf {
      addFilterFunction = pc.addVideoFilter
      removeFilterFunction = pc.removeVideoFilter
      removeFilterUsingStringFunction = pc.removeVideoFilter
    } else {
      addFilterFunction = pc.addAudioFilter
      removeFilterFunction = pc.removeAudioFilter
      removeFilterUsingStringFunction = pc.removeAudioFilter
    }

    if sender.state == .on {  // user activated filter
      if addFilterFunction(savedFilter.filterString) {
        pc.sendOSD(.addFilter(savedFilter.name))
      }
    } else {  // user deactivated filter
      if let asObject = MPVFilter(rawString: savedFilter.filterString),
         let index = filters.firstIndex(of: asObject) {
        // Remove the filter based on the index within the list of configured filters. This is the
        // preferred way to remove a filter as using the string representation is unreliable due to
        // filters that take multiple parameters having multiple valid string representations.
        if removeFilterFunction(savedFilter.filterString, index) {
          pc.sendOSD(.removeFilter)
        }
      } else {
        // If this occurs the MPVFilter method parseRawParamString may have not been able to parse
        // this kind of filter. Log the issue and attempt to remove the filter using the string
        // representation. For filters that have multiple valid string representations mpv may or
        // may not find and remove the filter.
        Logger.log("""
          Failed to locate filter: \(savedFilter.filterString)\nIn the list of filters:
          \n\(filtersAsString())
          """, level: .warning)
        if removeFilterUsingStringFunction(savedFilter.filterString) {
          pc.sendOSD(.removeFilter)
        }
      }
    }

    reloadTable()
  }

  @objc func deleteSavedFilterAction(_ sender: NSButton) {
    let row = savedFiltersTableView.row(for: sender)
    savedFilters.remove(at: row)
    reloadTable()
    syncSavedFilter()
  }

  @objc func editSavedFilterAction(_ sender: NSButton) {
    var row = savedFiltersTableView.clickedRow  // if double-clicking
    if row < 0 {
      row = savedFiltersTableView.row(for: sender)  // If using Edit button
    }
    guard row >= 0 && row < savedFiltersTableView.numberOfRows else {
      Logger.log("Cannot edit saved filter! Invalid row: \(row)", level: .verbose)
      return
    }
    Logger.log("Editing saved filter for row \(row)", level: .verbose)
    let savedFilter = savedFilters[row]
    showFilterSheet(editing: savedFilter, filterString: savedFilter.filterString)
  }
}

extension FilterWindowController: NSTableViewDelegate, NSTableViewDataSource {

  func numberOfRows(in tableView: NSTableView) -> Int {
    if tableView == currentFiltersTableView {
      return filters.count
    } else {
      return savedFilters.count
    }
  }

  func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
    if tableView == currentFiltersTableView {
      return tableColumn?.identifier == .key ? row.description : filters[at: row]?.stringFormat
    } else {
      return savedFilters[at: row]
    }
  }

  func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for tableColumn: NSTableColumn?, row: Int) {
    guard let value = object as? String, tableColumn?.identifier == .value else { return }

    if tableView == currentFiltersTableView {
      if let newFilter = MPVFilter(rawString: value) {
        filters[row] = newFilter
        setFilters()
      } else {
        Utility.showAlert("filter.incorrect", sheetWindow: window)
      }
    }
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    guard let identifier = tableColumn?.identifier else { return nil }
    let cell = tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView ?? makeCell(identifier)
    if tableView == savedFiltersTableView {
      // The keyboard icon before the shortcut; hidden for a filter without one.
      cell.imageView?.isHidden = savedFilters[row].shortcutKey.isEmpty
    }
    return cell
  }

  private func makeCell(_ identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
    let cell: NSTableCellView
    switch identifier {
    case .key:
      cell = makeLabelCell(alignment: .right, leading: 2, trailing: 6)
    case .value:
      cell = makeFilterStringCell()
    default:
      cell = makeSavedFilterCell()
    }
    cell.identifier = identifier
    return cell
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    updateButtonStatus()
  }

  func windowDidBecomeKey(_ notification: Notification) {
    updateButtonStatus()
  }

  private func updateButtonStatus() {
    let row = currentFiltersTableView.selectedRow
    removeButton.isEnabled = row >= 0
    saveButton.isEnabled = filterIsSaved[at: row] == false
  }

}

extension FilterWindowController: KeyRecordViewDelegate {
  func keyRecordView(_ view: KeyRecordView, recordedKeyDownWith event: NSEvent) {
    let stroke = KeyStroke(keyEquivalent: view.currentKey, modifiers: view.currentKeyModifiers)
    keyRecordViewLabel.attributedStringValue = stroke?.displayName ?? NSAttributedString(string: view.currentKey)
  }
}


extension FilterWindowController {
  @objc func confirmFilterSheetAction(_ sender: Any) {
    if let savedFilter = editingSavedFilter {
      savedFilter.name = filterNameTextField.stringValue
      savedFilter.filterString = filterStringTextField.stringValue
      savedFilter.shortcutKey = keyRecordView.currentKey
      savedFilter.shortcutKeyModifiers = keyRecordView.currentKeyModifiers
    } else {
      savedFilters.append(SavedFilter(name: filterNameTextField.stringValue,
                                      filterString: filterStringTextField.stringValue,
                                      shortcutKey: keyRecordView.currentKey,
                                      modifiers: keyRecordView.currentKeyModifiers))
    }
    reloadTable()
    syncSavedFilter()
    window!.endSheet(filterSheet)
  }

  @objc func cancelFilterSheetAction(_ sender: Any) {
    window!.endSheet(filterSheet)
  }
}


class NewFilterSheetViewController: NSViewController, NSTableViewDelegate, NSTableViewDataSource {
  private static let textAndTableWidthDifference = 20.0

  private unowned let filterWindow: FilterWindowController
  private let tableView = NSTableView()
  private let scrollContentView = FlippedView()
  private let addButton = ui.button("add")
  private var presetsWidthConstraint: NSLayoutConstraint!

  private var currentPreset: FilterPreset?
  private var currentBindings: [String: NSControl] = [:]
  private var presets: [FilterPreset] = []

  init(filterWindow: FilterWindowController) {
    self.filterWindow = filterWindow
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func loadView() {
    let view = NSView(frame: NSRect(x: 0, y: 0, width: 450, height: 200))

    // Presets on the left
    tableView.style = .fullWidth
    tableView.intercellSpacing = NSSize(width: 3, height: 2)
    tableView.headerView = nil
    tableView.rowHeight = 17
    tableView.allowsEmptySelection = false
    tableView.allowsColumnReordering = false
    tableView.allowsColumnResizing = false
    tableView.addTableColumn(NSTableColumn(identifier: .preset))
    let presetsScrollView = NSScrollView()
    presetsScrollView.translatesAutoresizingMaskIntoConstraints = false
    presetsScrollView.borderType = .bezelBorder
    presetsScrollView.hasVerticalScroller = true
    presetsScrollView.autohidesScrollers = true
    presetsScrollView.documentView = tableView

    // Settings of the selected preset on the right
    let settingsScrollView = NSScrollView()
    settingsScrollView.translatesAutoresizingMaskIntoConstraints = false
    settingsScrollView.drawsBackground = false
    settingsScrollView.hasVerticalScroller = true
    settingsScrollView.autohidesScrollers = true
    scrollContentView.translatesAutoresizingMaskIntoConstraints = false
    settingsScrollView.documentView = scrollContentView
    scrollContentView.padding(.top, .horizontal, from: settingsScrollView.contentView)

    let cancelButton = UIHelper.shared.button("general.cancel", target: self, action: #selector(sheetCancelBtnAction(_:)))
    cancelButton.keyEquivalent = "\u{1b}"
    addButton.target = self
    addButton.action = #selector(sheetAddBtnAction(_:))
    addButton.keyEquivalent = "\r"

    for subview in [presetsScrollView, settingsScrollView, cancelButton, addButton] {
      view.addSubview(subview)
    }
    presetsWidthConstraint = presetsScrollView.widthAnchor.constraint(equalToConstant: 160)
    presetsWidthConstraint.isActive = true
    presetsScrollView.padding(.leading(12))
    settingsScrollView.spacing(.leading(8), to: presetsScrollView).padding(.top(12), .trailing(12))
    presetsScrollView.padding(.top, .bottom, from: settingsScrollView)
    addButton.spacing(.top(8), to: settingsScrollView).padding(.trailing(12), .bottom(12))
    cancelButton.spacing(.trailing(12), to: addButton).padding(.leading(greaterThan: 20))
      .alignBaseline(with: addButton)

    self.view = view
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.dataSource = self
    tableView.delegate = self
    presets = filterWindow.filterType == MPVProperty.vf ? FilterPreset.vfPresets : FilterPreset.afPresets

    // Different locales have different text width requirements. Examine all content and fit table to widest item.
    var maxWidth = 0.0
    for preset in presets {
      let presetString = NSMutableAttributedString(string: preset.localizedName)
      let fontSize = NSFont.systemFontSize(for: .regular)
      let textFont = NSFont.systemFont(ofSize: fontSize)
      presetString.addAttribute(.font, value: textFont, range: NSRange(location: 0, length: presetString.length))
      let textWidth = presetString.size().width
      if textWidth > maxWidth {
        maxWidth = textWidth
      }
    }
    presetsWidthConstraint.constant = maxWidth + NewFilterSheetViewController.textAndTableWidthDifference
    view.layoutSubtreeIfNeeded()

    // Select first filter preset in table if nothing already selected
    if tableView.selectedRowIndexes.isEmpty {
      tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    }
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    if let view = tableView.makeView(withIdentifier: .preset, owner: self) {
      return view
    }
    let cell = makeLabelCell()
    cell.identifier = .preset
    return cell
  }

  func numberOfRows(in tableView: NSTableView) -> Int {
    return presets.count
  }

  func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
    return presets[at: row]?.localizedName
  }

  func tableViewSelectionDidChange(_ notification: Notification) {
    guard let preset = presets[at: tableView.selectedRow] else { return }
    showSettings(for: preset)
  }

  /** Render parameter controls at right side when selected a filter in the table. */
  func showSettings(for preset: FilterPreset) {
    currentPreset = preset
    currentBindings.removeAll()
    scrollContentView.subviews.forEach { $0.removeFromSuperview() }
    addButton.isEnabled = true

    let stackView = NSStackView()
    stackView.orientation = .vertical
    stackView.alignment = .leading
    stackView.translatesAutoresizingMaskIntoConstraints = false
    scrollContentView.addSubview(stackView)
    Utility.quickConstraints(["H:|-4-[v]-4-|", "V:|-4-[v]-4-|"], ["v": stackView])

    let generateInputs: (String, FilterParameter) -> Void = { (name, param) in
      stackView.addArrangedSubview(self.quickLabel(title: preset.localizedParamName(name)))
      let input = self.quickInput(param: param)
      // For preventing crash due to adding a filter with no name:
      if name == "name", preset.name.starts(with: "custom_"), let textField = input as? NSTextField {
        textField.delegate = self
        self.addButton.isEnabled = !textField.stringValue.isEmpty
      }
      stackView.addArrangedSubview(input)
      self.currentBindings[name] = input
    }
    for name in preset.paramOrder {
      generateInputs(name, preset.params[name]!)
    }
  }

  private func quickLabel(title: String) -> NSTextField {
    let label = NSTextField(frame: NSRect(x: 0, y: 0,
                                          width: scrollContentView.frame.width,
                                          height: 17))
    label.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
    label.stringValue = title
    label.drawsBackground = false
    label.isBezeled = false
    label.isSelectable = false
    label.isEditable = false
    label.usesSingleLineMode = false
    label.lineBreakMode = .byWordWrapping
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return label
  }

  /** Create the control from a `FilterParameter` definition. */
  private func quickInput(param: FilterParameter) -> NSControl {
    switch param.type {
    case .text:
      // Text field
      let label = NSTextField(frame: NSRect(x: 0, y: 0,
                              width: scrollContentView.frame.width - 8,
                              height: 22))
      label.stringValue = param.defaultValue.stringValue
      label.isSelectable = false
      label.isEditable = true
      label.lineBreakMode = .byClipping
      label.usesSingleLineMode = true
      label.cell?.isScrollable = true
      return label
    case .int:
      // Slider
      let slider = NSSlider(frame: NSRect(x: 0, y: 0,
                                          width: scrollContentView.frame.width - 8,
                                          height: 19))
      slider.minValue = Double(param.minInt!)
      slider.maxValue = Double(param.maxInt!)
      if let step = param.step {
        slider.numberOfTickMarks = (param.maxInt! - param.minInt!) / step + 1
        slider.allowsTickMarkValuesOnly = true
        slider.frame.size.height = 24
      }
      slider.intValue = Int32(param.defaultValue.intValue)
      return slider
    case .float:
      // Slider
      let slider = NSSlider(frame: NSRect(x: 0, y: 0,
                                          width: scrollContentView.frame.width - 8,
                                          height: 19))
      slider.minValue = Double(param.min!)
      slider.maxValue = Double(param.max!)
      slider.floatValue = param.defaultValue.floatValue
      return slider
    case .choose:
      // Choose
      let popupBtn = NSPopUpButton(frame: NSRect(x: 0, y: 0,
                                                 width: scrollContentView.frame.width - 8,
                                                 height: 26))
      popupBtn.addItems(withTitles: param.choices)
      return popupBtn
    }
  }

  @objc func sheetAddBtnAction(_ sender: Any) {
    filterWindow.window!.endSheet(filterWindow.newFilterSheet, returnCode: .OK)
    guard let preset = currentPreset else { return }
    // create instance
    let instance = FilterPresetInstance(from: preset)
    for (name, control) in currentBindings {
      switch preset.params[name]!.type {
      case .text:
        instance.params[name] = FilterParameterValue(string: control.stringValue)
      case .int:
        instance.params[name] = FilterParameterValue(int: Int(control.intValue))
      case .float:
        instance.params[name] = FilterParameterValue(float: control.floatValue)
      case .choose:
        instance.params[name] = FilterParameterValue(string: preset.params[name]!.choices[Int(control.intValue)])
      }
    }
    // create filter
    if filterWindow.addFilter(preset.transformer(instance)) {
      PlayerCore.lastActive.sendOSD(.addFilter(preset.localizedName))
    }
  }

  @objc func sheetCancelBtnAction(_ sender: Any) {
    filterWindow.window!.endSheet(filterWindow.newFilterSheet, returnCode: .cancel)
  }

}

/* For preventing crash due to adding filter with no name */
extension NewFilterSheetViewController: NSTextFieldDelegate {
  func controlTextDidChange(_ obj: Notification) {
    if let textField = obj.object as? NSTextField {
      self.addButton.isEnabled = !textField.stringValue.isEmpty
    }
  }
}
