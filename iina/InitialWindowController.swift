//
//  InitialWindowController.swift
//  iina
//
//  Created by lhc on 27/6/2017.
//  Copyright © 2017 lhc. All rights reserved.
//

import Cocoa

fileprivate let ui = UIHelper(scope: "initial")

fileprivate extension NSUserInterfaceItemIdentifier {
  static let openFile = NSUserInterfaceItemIdentifier("openFile")
  static let openURL = NSUserInterfaceItemIdentifier("openURL")
  static let playbackHistory = NSUserInterfaceItemIdentifier("playbackHistory")
}

class InitialWindowController: NSWindowController {
  weak var player: PlayerCore!

  var loaded = false

  var playbackHistoryTableView: NSTableView!

  private let observedPrefKeys: [Preference.Key] = [.themeMaterial]

  override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey : Any]?, context: UnsafeMutableRawPointer?) {
    guard let keyPath, let change else { return }

    switch keyPath {

    case Preference.Key.themeMaterial.rawValue:
      if let newValue = change[.newKey] as? Int {
        setMaterial(Preference.Theme(rawValue: newValue))
      }

    default:
      return
    }
  }

  private var playbackHistory: [PlaybackHistory] { HistoryController.shared.history }

  init(playerCore: PlayerCore) {
    self.player = playerCore
    super.init(window: nil)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func showWindow(_ sender: Any?) {
    if !loaded {
      createWindow()
    }
    super.showWindow(sender)
  }

  private func createWindow() {
    let paddingH = CGFloat(32)
    let tablePaddingV = CGFloat(32)

    let window = CommonWindow(
      contentRect: NSRect(x: 0, y: 0, width: 560, height: 440),
      styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    window.setFrameAutosaveName("IINAWelcomeWindow")
    window.titlebarAppearsTransparent = true
    window.titleVisibility = .hidden
    window.isMovableByWindowBackground = true

    let contentView = InitialWindowContentView()
    window.contentView = contentView
    window.initialFirstResponder = contentView

    let mainView = NSView()
    mainView.translatesAutoresizingMaskIntoConstraints = false
    mainView.wantsLayer = true
    contentView.addSubview(mainView)
    mainView.padding(.all)

    let visualEffectView = NSVisualEffectView()
    visualEffectView.translatesAutoresizingMaskIntoConstraints = false
    visualEffectView.blendingMode = .behindWindow
    visualEffectView.material = .underWindowBackground
    visualEffectView.state = .active
    mainView.addSubview(visualEffectView)
    visualEffectView.padding(.all)

    let overlayView = GradientOverlayView()
    overlayView.translatesAutoresizingMaskIntoConstraints = false
    mainView.addSubview(overlayView)
    overlayView.padding(.all)

    let infoButton = NSButton()
    infoButton.translatesAutoresizingMaskIntoConstraints = false
    infoButton.bezelStyle = .circular
    infoButton.isBordered = false
    infoButton.controlSize = .large
    infoButton.image = .sf("info.circle")?.tinted(.systemOrange)
    infoButton.target = self
    infoButton.action = #selector(showBetaInfoPopover)
    mainView.addSubview(infoButton)
    infoButton.padding(.trailing(16), .top(16))

    // header

    let iconImage = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
    let appIcon = ui.image(iconImage, size: 68)
    appIcon.translatesAutoresizingMaskIntoConstraints = false

    let iinaLabel = NSTextField(labelWithString: "IINA")
    iinaLabel.font = .systemFont(ofSize: 20, weight: .bold)
    let versionLabel = NSTextField(labelWithString: "")
    versionLabel.translatesAutoresizingMaskIntoConstraints = false
    versionLabel.textColor = .secondaryLabelColor

    let header = ui.hStack(spacing: 12, appIcon, ui.vStack(spacing: 4, iinaLabel, versionLabel))
    mainView.addSubview(header)
    header.padding(.top(48), .leading(paddingH - 6), .trailing(paddingH))

    // open button

    let openFileButton = ui.button("open", target: AppDelegate.shared,
                                   action: #selector(AppDelegate.openFile(_:)))
    let openURLButton = ui.button("open_url", target: AppDelegate.shared,
                                  action: #selector(AppDelegate.openURL(_:)))
    let openUPnPButton = NSButton(title: NSLocalizedString("upnp.welcome.open", comment: "DLNA…"),
                                  target: AppDelegate.shared,
                                  action: #selector(AppDelegate.showUPnPBrowser(_:)))
    openUPnPButton.translatesAutoresizingMaskIntoConstraints = false
    openFileButton.controlSize = .large
    openURLButton.controlSize = .large
    openUPnPButton.controlSize = .large
    let actions = ui.hStack(spacing: 12, openFileButton, openURLButton, openUPnPButton)
    mainView.addSubview(actions)
    actions.padding(.top(64), .trailing(paddingH))

    // playback history table

    self.playbackHistoryTableView = HoverSelectTableView()
    playbackHistoryTableView.headerView = nil
    playbackHistoryTableView.backgroundColor = .clear
    playbackHistoryTableView.rowHeight = 32
    playbackHistoryTableView.style = .plain
    playbackHistoryTableView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
    playbackHistoryTableView.intercellSpacing = NSSize(width: 0, height: playbackHistoryTableView.intercellSpacing.height)
    playbackHistoryTableView.addTableColumn(NSTableColumn(identifier: .playbackHistory))
    let scrollView = NSScrollView()
    scrollView.translatesAutoresizingMaskIntoConstraints = false
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.verticalScroller?.controlSize = .mini
    scrollView.documentView = playbackHistoryTableView

    mainView.addSubview(scrollView)
    scrollView.spacing(.top(tablePaddingV), to: header).padding(.bottom(tablePaddingV), .horizontal(paddingH - 6))

    self.window = window
    // make the content view the first responder, so key events are received by keyDown()
    playbackHistoryTableView.refusesFirstResponder = true
    window.autorecalculatesKeyViewLoop = false
    window.initialFirstResponder = contentView
    window.makeFirstResponder(nil)

    loaded = true
    appIcon.unregisterDraggedTypes()
    contentView.registerForDraggedTypes([.nsFilenames, .nsURL, .string])

    let infoDict = InfoDictionary.shared
    let (version, build) = infoDict.version
    switch infoDict.buildType {
    case .release:
      versionLabel.stringValue = version
      infoButton.isHidden = true
    case .beta:
      versionLabel.stringValue = "\(version) (build \(build))"
    case .nightly:
      versionLabel.stringValue = "\(version)+g\(infoDict.shortCommitSHA ?? "")"
    case .debug:
      versionLabel.stringValue = "\(version)+g\(infoDict.shortCommitSHA ?? "")"
    }

    playbackHistoryTableView.delegate = self
    playbackHistoryTableView.dataSource = self
    playbackHistoryTableView.action = #selector(self.onTableClicked)
    setMaterial(Preference.enum(for: .themeMaterial))
    observedPrefKeys.forEach { key in
      UserDefaults.standard.addObserver(self, forKeyPath: key.rawValue, options: .new, context: nil)
    }
    NotificationCenter.default.addObserver(forName: .iinaHistoryUpdated, object: nil, queue: .main) { [weak self] _ in
      self?.reloadData()
    }
    reloadData()
  }

  @objc private func showBetaInfoPopover(_ sender: NSButton) {
    let width = CGFloat(240)
    let labels = [
      "announcement",
      "want_to_rollback",
      "rollback",
      "found_bug",
      "bug_report"
    ].enumerated().map { (index, key) in
      let label = ui.label(key, wrapping: true, canCompress: false)
      label.size(width: width)
      if index == 0 {
        label.textColor = .secondaryLabelColor
        label.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
      } else {
        label.font = if index % 2 == 1 {
          NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        } else {
          NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        }
      }
      label.setHTMLValue(ui.localized(key))
      return label
    }
    let view = NSView()
    let stackView = ui.vStack(spacing: 10, labels)
    view.addSubview(stackView)
    stackView.padding(.all(20))
    let popover = NSPopover()
    popover.behavior = .transient
    popover.contentViewController = NSViewController()
    popover.contentViewController?.view = view
    popover.contentSize = NSSize(width: width + 20 * 2, height: 200)
    popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
  }

  private func setMaterial(_ theme: Preference.Theme?) {
    guard let window, let theme else { return }
    window.appearance = NSAppearance(iinaTheme: theme)
  }

  @objc func onTableClicked() {
    openHistoryItemFromTable(playbackHistoryTableView.clickedRow)
  }

  private func openHistoryItemFromTable(_ rowIndex: Int) {
    guard let entry = playbackHistory[at: rowIndex], isAvailable(entry) else { return }
    player.openURL(entry.url)
  }

  // MARK: - Row actions

  private func entry(for sender: NSView) -> PlaybackHistory? {
    playbackHistory[at: playbackHistoryTableView.row(for: sender)]
  }

  @objc func revealInHistoryAction(_ sender: NSButton) {
    guard let entry = entry(for: sender) else { return }
    AppDelegate.shared.historyWindow.reveal(entry)
  }

  @objc func showInFinderAction(_ sender: NSButton) {
    guard let entry = entry(for: sender), entry.url.isFileURL, isAvailable(entry) else { return }
    NSWorkspace.shared.activateFileViewerSelecting([entry.url])
  }

  @objc func deleteAction(_ sender: NSButton) {
    guard let entry = entry(for: sender) else { return }
    Utility.quickAskPanel("delete_history", sheetWindow: window) { respond in
      guard respond == .alertFirstButtonReturn else { return }
      HistoryController.shared.remove([entry])
    }
  }

  private func isAvailable(_ entry: PlaybackHistory) -> Bool {
    !entry.url.isFileURL || FileManager.default.fileExists(atPath: entry.url.path)
  }

  func reloadData() {
    guard loaded else { return }
    playbackHistoryTableView.reloadData()
    if playbackHistoryTableView.numberOfRows > 0 {
      playbackHistoryTableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
    }
  }
}

extension InitialWindowController: NSTableViewDelegate, NSTableViewDataSource {

  func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
    return GrayHighlightRowView()
  }

  func numberOfRows(in tableView: NSTableView) -> Int {
    return playbackHistory.count
  }

  func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
    let cell = tableView.makeView(withIdentifier: .playbackHistory, owner: self) as? PlaybackHistoryCellView
      ?? PlaybackHistoryCellView(target: self)
    cell.showsActions = tableView.isRowSelected(row)

    // History can change on a background thread between numberOfRows and this call, so don't index unchecked
    guard let entry = playbackHistory[at: row] else { return cell }
    let available = isAvailable(entry)
    let isFile = entry.url.isFileURL
    if isFile {
      cell.imageView?.image = NSWorkspace.shared.icon(forFile: entry.url.path)
    } else {
      cell.imageView?.image = .sf("network")
    }
    cell.textField?.stringValue = isFile ? entry.name : entry.title ?? entry.url.absoluteString
    cell.textField?.textColor = available ? .controlTextColor : .disabledControlTextColor
    cell.showInFinderButton.isHidden = !isFile || !available
    return cell
  }

  override func keyDown(with event: NSEvent) {
    let keyChar = KeyCodeHelper.keyMap[event.keyCode]?.0
    switch keyChar {
      case "ENTER", "KP_ENTER":  // RETURN or (keypad ENTER)
        openHistoryItemFromTable(playbackHistoryTableView.selectedRow)
      case "DOWN", "UP":  // DOWN or UP arrow: the table moves the selection and scrolls
        playbackHistoryTableView.keyDown(with: event)
      default:
        super.keyDown(with: event)
    }
  }
}


class InitialWindowContentView: NSView {

  var player: PlayerCore {
    return (window!.windowController as! InitialWindowController).player
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    return player.acceptFromPasteboard(sender)
  }

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    return player.openFromPasteboard(sender, useGlobalOpenRouting: true)
  }

}


fileprivate class GrayHighlightRowView: NSTableRowView {
  override var isSelected: Bool {
    didSet {
      for case let cell as PlaybackHistoryCellView in subviews {
        cell.showsActions = isSelected
      }
    }
  }

  override func drawSelection(in dirtyRect: NSRect) {
    NSColor.initialWindowRowHighlight.setFill()
    NSBezierPath(roundedRect: bounds, xRadius: 4, yRadius: 4).fill()
  }
}

fileprivate class PlaybackHistoryCellView: NSTableCellView {
  private static let fadeWidth: CGFloat = 24

  let showInFinderButton: NSButton
  private let actionsView: NSStackView
  private let labelFadeMask = CAGradientLayer()

  var showsActions = false {
    didSet {
      actionsView.isHidden = !showsActions
      textField?.layer?.mask = showsActions ? labelFadeMask : nil
    }
  }

  init(target: AnyObject) {
    let revealInHistoryButton = Self.makeButton(symbols: "clock.arrow.trianglehead.counterclockwise.rotate.90", "clock.arrow.circlepath",
                                                tooltip: ui.localized("reveal_in_history"),
                                                target: target, action: #selector(InitialWindowController.revealInHistoryAction(_:)))
    showInFinderButton = Self.makeButton(symbols: "finder", "folder",
                                         tooltip: UIHelper.shared.localized("history_window.menu.show_in_finder"),
                                         target: target, action: #selector(InitialWindowController.showInFinderAction(_:)))
    let deleteButton = Self.makeButton(symbols: "trash",
                                       tooltip: UIHelper.shared.localized("history_window.menu.delete"),
                                       target: target, action: #selector(InitialWindowController.deleteAction(_:)))
    actionsView = ui.hStack(spacing: 2, revealInHistoryButton, showInFinderButton, deleteButton)
    super.init(frame: .zero)
    identifier = .playbackHistory

    let icon = ui.image(nil, size: 20)
    icon.translatesAutoresizingMaskIntoConstraints = false
    let label = NSTextField(labelWithString: "")
    label.translatesAutoresizingMaskIntoConstraints = false
    label.lineBreakMode = .byTruncatingMiddle
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    label.wantsLayer = true
    imageView = icon
    textField = label
    addSubview(icon)
    addSubview(label)
    icon.padding(.leading(8))
    icon.center(.y)
    label.spacing(.leading(6), to: icon)
    label.padding(.trailing(8))
    label.center(.y)

    labelFadeMask.colors = [NSColor.black.cgColor, NSColor.clear.cgColor]

    actionsView.isHidden = true
    addSubview(actionsView)
    actionsView.padding(.trailing(4))
    actionsView.center(.y)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layout() {
    super.layout()
    guard let label = textField, label.frame.width > 0 else { return }
    let isRTL = userInterfaceLayoutDirection == .rightToLeft
    let fadeEnd = isRTL ? label.frame.maxX - actionsView.frame.maxX : actionsView.frame.minX - label.frame.minX
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    labelFadeMask.startPoint = CGPoint(x: isRTL ? 1 : 0, y: 0.5)
    labelFadeMask.endPoint = CGPoint(x: isRTL ? 0 : 1, y: 0.5)
    labelFadeMask.frame = label.bounds
    labelFadeMask.locations = [fadeEnd - Self.fadeWidth, fadeEnd].map { ($0 / label.frame.width) as NSNumber }
    CATransaction.commit()
  }

  private static func makeButton(symbols: String..., tooltip: String, target: AnyObject, action: Selector) -> NSButton {
    let image = NSImage.sf(symbols, withConfiguration: .init(pointSize: 15, weight: .regular))!
    let button = NSButton(image: image, target: target, action: action)
    button.translatesAutoresizingMaskIntoConstraints = false
    button.isBordered = false
    button.bezelStyle = .accessoryBarAction
    button.contentTintColor = .secondaryLabelColor
    button.toolTip = tooltip
    button.setAccessibilityLabel(tooltip)
    button.size(width: 26, height: 26)
    return button
  }
}

class GradientOverlayView: NSView {
  private let gradientLayer = CAGradientLayer()

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    wantsLayer = true
    layer = gradientLayer
    updateColors()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateColors()
  }

  private func updateColors() {
    gradientLayer.colors = effectiveAppearance.isDark ?
      [NSColor.black.withAlphaComponent(0.4).cgColor, NSColor.black.withAlphaComponent(0.1).cgColor] :
      [NSColor.black.withAlphaComponent(0.1).cgColor, NSColor.black.withAlphaComponent(0).cgColor]
  }
}
