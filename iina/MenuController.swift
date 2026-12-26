//
//  MenuController.swift
//  iina
//
//  Created by lhc on 31/8/16.
//  Copyright © 2016 lhc. All rights reserved.
//

import Cocoa

fileprivate func sameKeyAction(_ lhs: [String], _ rhs: [String], _ normalizeLastNum: Bool, _ numRange: ClosedRange<Double>?) -> (Bool, Double?, Any?) {
  var lhs = lhs
  var extraData: Any? = nil
  if lhs.first == "seek", rhs.first == "seek", lhs.count > 2, let last = lhs.last {
    // This is a seek command that includes flags. Adjust the command before checking for a match.
    if lhs.count == 4 {
      // The original mpv seek command required that the keyframes and exact flags be passed as a
      // 3rd parameter. This is considered deprecated but still supported by mpv. Convert this to
      // the current command format by combining the flags using a "+" separator.
      lhs[2] = "\(lhs[2])+\(lhs[3])"
      lhs = [String](lhs.dropLast())
    }
    var splitArray = last.split(whereSeparator: { $0 == "+" })
    if let index = splitArray.firstIndex(of: "relative") {
      // The mpv seek command seeks relative to current position by default. Because of that the
      // seek command used by menu items does not specify this flag. Ignore it when checking for a
      // match.
      splitArray.remove(at: index)
    }
    if let index = splitArray.firstIndex(of: "exact") {
      // Alter the behavior of the menu item by passing this flag on the side as extra data.
      splitArray.remove(at: index)
      extraData = Preference.SeekOption.exact
    }
    // NOTE at this time PlayerCore does not support specifying the keyframes flag, so it can't
    // be specified on the side as extra data as is done for exact. Although the mpv seek command
    // normally defaults to seeking by keyframes, that default can be changed by the hr-seek option.
    // When hr-seek has been set to enable exact seeks by default the keyframes flag will override
    // that default.
    if splitArray.isEmpty {
      // All flags were recognized as ones we do not need to consider when checking for a match.
      lhs = [String](lhs.dropLast())
    }
  }
  guard lhs.count > 0 && lhs.count == rhs.count else {
    return (false, nil, nil)
  }
  if normalizeLastNum {
    for i in 0..<lhs.count-1 {
      if lhs[i] != rhs[i] {
        return (false, nil, nil)
      }
    }
    guard let ld = Double(lhs.last!), let rd = Double(rhs.last!) else {
      return (false, nil, nil)
    }
    if let range = numRange {
      return (range.contains(ld), ld, extraData)
    } else {
      return (ld == rd, ld, extraData)
    }
  } else {
    for i in 0..<lhs.count {
      if lhs[i] != rhs[i] {
        return (false, nil, nil)
      }
    }
  }
  return (true, nil, nil)
}

/// Describes which key bindings a menu item takes its key equivalent from.
///
/// Declared on items in `MainMenuBuilder` with `keyBinding(iina:)` / `keyBinding(mpv:...)`, and applied by
/// `MenuController.updateKeyEquivalentsFrom(_:)`.
struct MenuKeyBinding {
  let isIINACommand: Bool
  let action: [String]
  // Whether the last argument of `action` is parsed as a number.
  let normalizeLastNum: Bool
  // If set, a key binding whose last argument is in this range also matches, and the item adopts that value.
  let numRange: ClosedRange<Double>?
  let l10nKey: String?
}

final class MenuItemWrapper {
  let item: NSMenuItem
  let submenu: MenuWrapper?
  var keyBinding: MenuKeyBinding?
  /// Functions that update the item before its menu opens. There are 3 kinds:
  /// 1. `.title { ... }` returns a string and sets the menu item title.
  /// 2. `.isChecked { ... }` returns a Bool and sets the check mark.
  /// 3. `.onUpdate { item in ... }`. This is the generic one which can do anything.
  var updates: [@MainActor (NSMenuItem) -> Void] = []

  init(_ item: NSMenuItem, submenu: MenuWrapper? = nil) {
    self.item = item
    self.submenu = submenu
  }

  @MainActor func update() {
    for update in updates {
      update(item)
    }
  }
}

final class MenuWrapper: NSObject, NSMenuDelegate {
  let menu: NSMenu
  let items: [MenuItemWrapper]
  /// The item that shows this menu as a submenu in its parent menu.
  private(set) lazy var item: NSMenuItem = {
    let item = NSMenuItem(title: self.menu.title, action: nil, keyEquivalent: "")
    item.submenu = self.menu
    return item
  }()

  /// Called before the menu is displayed. Can be used to rebuild the menu.
  var onOpen: (@MainActor (NSMenu) -> Void)?
  /// If set, called for each item in the menu to decide whether the item is checked.
  var isItemChecked: (@MainActor (NSMenuItem) -> Bool)?
  /// Keeps a preference observer that rebuilds this menu.
  var preferenceObserver: Preference.Observer?

  private unowned let controller: MenuController

  init(_ menu: NSMenu, controller: MenuController, @MenuItemsBuilder items: () -> [MenuItemWrapper]) {
    self.menu = menu
    self.controller = controller
    self.items = items()
    super.init()
    self.items.forEach { menu.addItem($0.item) }
  }

  /// Updates the menu before it is displayed, in the following order:
  /// 1. `onOpen` is called to rebuild the menu.
  /// 2. The declared items call their update functions in `updates`.
  /// 3. `isItemChecked` is called to add tick mark to the correct items.
  /// All of these functions are optional.
  ///
  /// AppKit also calls this before searching the menu for a key equivalent, since the wrapper doesn't implement
  /// `menuHasKeyEquivalent(_:for:target:action:)`. That search only needs key equivalents, so the update is skipped:
  /// the items that have key equivalents (declared, saved filter and plugin items) are kept up to date without it,
  /// and rebuilding e.g. the playlist menu or sending plugins `.menuUpdate` on every key press would be wasteful.
  func menuNeedsUpdate(_ menu: NSMenu) {
    // If all menu items are disabled do not update the menus.
    guard !controller.isDisabled, menu.propertiesToUpdate.contains(.propertyItemTitle) else { return }
    onOpen?(menu)
    for item in items {
      item.update()
    }
    if let isItemChecked {
      for item in menu.items {
        item.state = isItemChecked(item) ? .on : .off
      }
    }
  }
}

class MenuController: NSObject {
  /// The main menu built by `MainMenuBuilder`. Keeps the wrappers alive, since they are the menus' delegates.
  var mainMenu: MenuWrapper?
  /// The hidden menu holding extra items for key bindings, see `updateKeyEquivalentsFrom(_:)`.
  let otherKeyBindingsMenu = NSMenu()
  /// The Plugin menu, rebuilt by `updatePluginMenu()` whenever plugins or the active player change.
  let pluginMenu = NSMenu()

  /// If `true` then all menu items are disabled.
  private(set) var isDisabled = false

  // MARK: - Update Menus

  // These are called by `MainMenuBuilder`-declared menus when they open.
  func updatePlaylist(_ playlistMenu: NSMenu) {
    playlistMenu.removeAllItems()
    PlayerCore.active.info.$playlist.withLock { playlist in
      for (index, item) in playlist.enumerated() {
        playlistMenu.addItem(withTitle: item.filenameForDisplay, action: #selector(MainMenuActionHandler.menuPlaylistItem(_:)),
                             tag: index, obj: nil, stateOn: item.isCurrent)
      }
    }
  }

  func updateChapterList(_ chapterMenu: NSMenu) {
    chapterMenu.removeAllItems()
    let player = PlayerCore.active
    let info = player.info
    let chapters = info.chapters
    let padder = { (time: String) -> String in
      let standard = (chapters.last?.time.stringRepresentation ?? "").reversed()
      return String((time.reversed() + standard[standard.index(standard.startIndex, offsetBy: time.count)...].map {
        $0 == ":" ? ":" : "0"
      }).reversed())
    }
    player.syncPositionIfNeeded()
    for (index, chapter) in chapters.enumerated() {
      let menuTitle = "\(padder(chapter.time.stringRepresentation)) – \(chapter.title)"
      let nextChapterTime = chapters[at: index+1]?.time ?? Constants.Time.infinite
      let isPlaying = info.videoPosition?.between(chapter.time, nextChapterTime) ?? false
      let menuItem = NSMenuItem(title: menuTitle, action: #selector(MainMenuActionHandler.menuChapterSwitch(_:)), keyEquivalent: "")
      menuItem.tag = index
      menuItem.state = isPlaying ? .on : .off
      menuItem.attributedTitle = NSAttributedString(string: menuTitle, attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 0, weight: .regular)])
      chapterMenu.addItem(menuItem)
    }
  }

  func updateTracks(forMenu menu: NSMenu, type: MPVTrack.TrackType) {
    let info = PlayerCore.active.info
    menu.removeAllItems()
    let noTrackMenuItem = NSMenuItem(title: Constants.String.trackNone, action: #selector(MainMenuActionHandler.menuChangeTrack(_:)), keyEquivalent: "")
    noTrackMenuItem.representedObject = MPVTrack.emptyTrack(for: type)
    if info.trackId(type) == 0 {  // no track
      noTrackMenuItem.state = .on
    }
    menu.addItem(noTrackMenuItem)
    for track in info.trackList(type) {
      menu.addItem(withTitle: track.readableTitle, action: #selector(MainMenuActionHandler.menuChangeTrack(_:)),
                             tag: nil, obj: (track, type), stateOn: track.id == info.trackId(type))
    }
  }

  func updateAudioDevice(_ audioDeviceMenu: NSMenu) {
    let devices = PlayerCore.active.getAudioDevices()
    let currAudioDevice = PlayerCore.active.mpv.getString(MPVProperty.audioDevice)
    audioDeviceMenu.removeAllItems()
    devices.forEach { device in
      audioDeviceMenu.addItem(withTitle: String(describing: device),
                              action: #selector(AppDelegate.menuSelectAudioDevice(_:)), tag: nil,
                              obj: device.name, stateOn: device.name == currAudioDevice)
    }
  }

  func updateOnlineSubSourceMenu(_ onlineSubSourceMenu: NSMenu) {
    OnlineSubtitle.populateMenu(onlineSubSourceMenu,
                                action: #selector(MainMenuActionHandler.menuFindOnlineSub(_:)))
  }

  func updateSavedFilterStates(_ menu: NSMenu, type: String) {
    let filters = PlayerCore.active.mpv.getFilters(type)
    for item in menu.items {
      if let string = (item.representedObject as? String), let asObject = MPVFilter(rawString: string) {
        // Filters that support multiple parameters have more than one valid string representation.
        // Must compare filters using their object representation.
        item.state = filters.contains { $0 == asObject } ? .on : .off
      }
    }
  }

  func updatePluginMenu() {
    let isDisplayingPluginsPanel = PlayerCore.active.mainWindow.sidebars.isShowing(.plugins)
    let managePluginsItem = NSMenuItem(
      title: Constants.String.managePlugins,
      action: #selector(AppDelegate.showPluginPreferences(_:)),
      keyEquivalent: "")
    let showPanelItem = NSMenuItem(
      title: isDisplayingPluginsPanel ? Constants.String.hidePluginsPanel : Constants.String.showPluginsPanel,
      action: #selector(MainMenuActionHandler.showPluginsPanel(_:)),
      keyEquivalent: "")
    let developerTool = NSMenuItem()
    let reloadPluginsItem = NSMenuItem(
      title: NSLocalizedString("menu.reload_plugins", comment: "Reload All Plugins"),
      action: #selector(AppDelegate.reloadAllPlugins(_:)),
      keyEquivalent: "")

    pluginMenu.removeAllItems()
    pluginMenu.addItem(managePluginsItem)
    pluginMenu.addItem(showPanelItem)
    pluginMenu.addItem(.separator())

    developerTool.title = NSLocalizedString("menu.developer_tool", comment: "Developer Tool")
    developerTool.submenu = NSMenu()

    var errorList: [(String, String)] = []
    for (index, instance) in PlayerCore.active.plugins.enumerated() {
      var counter = 0
      var rootMenu: NSMenu! = pluginMenu
      let menuItems = (instance.plugin.globalInstance?.menuItems ?? []) + instance.menuItems

      if !menuItems.isEmpty {
        if index != 0 {
          pluginMenu.addItem(.separator())
        }

        if #available(macOS 14.0, *) {
          pluginMenu.addItem(.sectionHeader(title: instance.plugin.name))
        } else {
          pluginMenu.addItem(withTitle: instance.plugin.name, enabled: false)
        }

        for item in menuItems {
          if counter == 5 {
            Logger.log("Please avoid adding too much first-level menu items. IINA will only display the first 5 of them.",
                       level: .warning, subsystem: instance.subsystem)
            let moreItem = NSMenuItem()
            moreItem.title = NSLocalizedString("menu.more_plugin", comment: "More…")
            rootMenu = NSMenu()
            moreItem.submenu = rootMenu
            pluginMenu.addItem(moreItem)
          }
          add(menuItemDef: item, to: rootMenu, for: instance, errorList: &errorList)
          counter += 1
        }
      }

      let devToolItem = NSMenuItem()
      devToolItem.title = instance.plugin.name
      developerTool.submenu?.addItem(
        menuItem(forPluginInstance: instance, tag: JavasctiptDevTool.JSMenuItemInstance))
      if let globalInst = instance.plugin.globalInstance {
        developerTool.submenu?.addItem(
          menuItem(forPluginInstance: globalInst, tag: JavasctiptDevTool.JSMenuItemInstance))
      }
    }

    if errorList.count > 0 {
      let item = NSMenuItem(title: NSLocalizedString("menu.conflicting_shortcuts", comment: "Conflicting key shortcuts…"), action: nil, keyEquivalent: "")
      if #available(macOS 14.0, *) {
        item.badge = NSMenuItemBadge.alerts(count: errorList.count)
      }
      pluginMenu.insertItem(item, at: 0)
    }

    pluginMenu.addItem(.separator())
    pluginMenu.addItem(developerTool)
    pluginMenu.addItem(reloadPluginsItem)

  }

  @discardableResult
  private func add(menuItemDef item: JavascriptPluginMenuItem,
                   to menu: NSMenu,
                   for plugin: JavascriptPluginInstance,
                   errorList: inout [(String, String)]) -> NSMenuItem {
    if (item.isSeparator) {
      let item = NSMenuItem.separator()
      menu.addItem(item)
      return item
    }

    let menuItem: NSMenuItem
    if item.action == nil {
      menuItem = menu.addItem(withTitle: item.title, action: nil, target: plugin, obj: item)
    } else {
      menuItem = menu.addItem(withTitle: item.title,
                              action: #selector(plugin.menuItemAction(_:)),
                              target: plugin,
                              obj: item)
    }

    menuItem.isEnabled = item.enabled
    menuItem.state = item.selected ? .on : .off
    if let key = item.keyBinding {
      if PlayerCore.keyBindings[key] != nil {
        errorList.append((plugin.plugin.name, key))
      } else if let (kEqv, kMdf) = KeyCodeHelper.macOSKeyEquivalent(from: key) {
        menuItem.keyEquivalent = kEqv
        menuItem.keyEquivalentModifierMask = kMdf
      }
    }
    if !item.items.isEmpty {
      menuItem.submenu = NSMenu()
      for submenuItem in item.items {
        add(menuItemDef: submenuItem, to: menuItem.submenu!, for: plugin, errorList: &errorList)
      }
    }
    item.nsMenuItem = menuItem
    return menuItem
  }

  // MARK: - Others

  func updateSavedFilters(_ menu: NSMenu, type: String) {
    let isVideo = type == MPVProperty.vf
    let filters = Preference.array(for: isVideo ? .savedVideoFilters : .savedAudioFilters)?.compactMap(SavedFilter.init(dict:)) ?? []
    menu.removeAllItems()
    for filter in filters {
      let menuItem = NSMenuItem()
      menuItem.title = filter.name
      menuItem.action = isVideo ? #selector(MainMenuActionHandler.menuToggleVideoFilterString(_:)) : #selector(MainMenuActionHandler.menuToggleAudioFilterString(_:))
      menuItem.keyEquivalent = filter.shortcutKey
      menuItem.keyEquivalentModifierMask = filter.shortcutKeyModifiers
      menuItem.representedObject = filter.filterString
      menu.addItem(menuItem)
    }
  }

  /// Sets the key equivalents of the menu items that declare a `MenuKeyBinding` from the given key bindings.
  ///
  /// A menu item gets the key equivalent of the first key binding whose action matches its own. Key bindings with the
  /// same action as an already bound item get a duplicate item in the hidden "Other Actions From Key Bindings" menu.
  func updateKeyEquivalentsFrom(_ keyBindings: [KeyMapping]) {
    guard let mainMenu else { return }
    var otherActionsMenuItems: [NSMenuItem] = []

    /// Loop over all menu items which can be matched with one or more `KeyMapping`s
    for (menuItem, binding) in keyBindableMenuItems(in: mainMenu) {
      /// Loop over all key bindings. Examine each binding's action and see if it is equivalent to `menuItem`'s action
      var didBindMenuItem = false
      for kb in keyBindings {
        guard kb.isIINACommand == binding.isIINACommand else { continue }
        let (sameAction, value, extraData) = sameKeyAction(kb.action, binding.action, binding.normalizeLastNum, binding.numRange)
        if sameAction, let (kEqv, kMdf) = KeyCodeHelper.macOSKeyEquivalent(from: kb.normalizedMpvKey) {
          /// If we got here, `KeyMapping`'s action qualifies for being bound to `menuItem`.
          let kbMenuItem: NSMenuItem

          if didBindMenuItem {
            /// This `KeyMapping` matches a menu item whose key equivalent was set from a different `KeyMapping`.
            /// There can only be one key equivalent per menu item, so we will create a duplicate menu item and put it in a hidden menu.
            kbMenuItem = NSMenuItem(title: menuItem.title, action: menuItem.action, keyEquivalent: "")
            kbMenuItem.tag = menuItem.tag
            otherActionsMenuItems.append(kbMenuItem)
          } else {
            /// This `KeyMapping` was the first match found for this menu item.
            kbMenuItem = menuItem
            didBindMenuItem = true
          }
          updateMenuItem(kbMenuItem, kEqv: kEqv, kMdf: kMdf, l10nKey: binding.l10nKey, value: value, extraData: extraData)
        }
      }

      if !didBindMenuItem {
        // Need to regenerate `title` and `representedObject` from their default values.
        // This is needed for the case where the menu item previously matched to a key binding, but now there is no match.
        // Obviously this is a little kludgey, but it avoids having to do a big refactor and/or writing a bunch of new code.
        let (_, value, extraData) = sameKeyAction(binding.action, binding.action, binding.normalizeLastNum, binding.numRange)
        // An "alternate" menu item appear is intended to replace a "normal" menu item in the menu if its modifier key is held down
        // (typically Option). But this key needs to be specified in its modifier flags, or the item may never appear.
        let modifiers: NSEvent.ModifierFlags = menuItem.isAlternate ? [.option] : []
        updateMenuItem(menuItem, kEqv: "", kMdf: modifiers, l10nKey: binding.l10nKey, value: value, extraData: extraData)
      }
    }

    updateOtherKeyBindings(replacingAllWith: otherActionsMenuItems)
  }

  func updateOtherKeyBindings(replacingAllWith newItems: [NSMenuItem]) {
    otherKeyBindingsMenu.removeAllItems()
    for item in newItems {
      otherKeyBindingsMenu.addItem(item)
    }
  }

  /// All items in `menu` and its submenus that declare a key binding, in menu order.
  private func keyBindableMenuItems(in menu: MenuWrapper) -> [(NSMenuItem, MenuKeyBinding)] {
    var result: [(NSMenuItem, MenuKeyBinding)] = []
    for child in menu.items {
      if let binding = child.keyBinding {
        result.append((child.item, binding))
      }
      if let submenu = child.submenu {
        result += keyBindableMenuItems(in: submenu)
      }
    }
    return result
  }

  /// Updates the key equivalent of the given menu item.
  /// May also update its title and representedObject, for items which can change based on some param value(s).
  private func updateMenuItem(_ menuItem: NSMenuItem, kEqv: String, kMdf: NSEvent.ModifierFlags, l10nKey: String?, value: Double?, extraData: Any?) {
    menuItem.keyEquivalent = kEqv
    menuItem.keyEquivalentModifierMask = kMdf

    if let value, let l10nKey {
      menuItem.title = String(format: NSLocalizedString(l10nKey, comment: ""), abs(value).groupedStringUpTo6Decimals)
      if let extraData {
        menuItem.representedObject = (value, extraData)
      } else {
        menuItem.representedObject = value
      }
    } else {
      // Clear any previous value
      menuItem.representedObject = nil
    }
  }

  /// Disable all menu items.
  ///
  /// This method is used during application termination to stop any further input from the user and when displaying alerts.
  func disableAllMenus() {
    isDisabled = true
    setIsEnabledInAllMenuItems(NSApp.mainMenu!, false)
  }

  func enableAllMenus() {
    isDisabled = false
    setIsEnabledInAllMenuItems(NSApp.mainMenu!, true)
  }

  /// Set `isEnabled` to the given value in all menu items in the given menu and any submenus.
  ///
  /// This method recursively descends through the entire tree of menu items setting `isEnabled` in all items.
  /// - Parameter menu: Menu to disable or enable.
  /// - Parameter value: Value to set `isEnabled` to.
  private func setIsEnabledInAllMenuItems(_ menu: NSMenu, _ value: Bool) {
    for item in menu.items {
      if item.hasSubmenu {
        setIsEnabledInAllMenuItems(item.submenu!, value)
      }
      item.isEnabled = value
    }
  }
}
