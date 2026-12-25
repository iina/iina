//
//  KeyStroke.swift
//  iina
//
//  Created by Hechen Li on 2026-12-24.
//  Copyright © 2026 lhc. All rights reserved.
//

import AppKit
import Carbon.HIToolbox

fileprivate let ui = UIHelper(scope: "keybinding")

fileprivate func charFromString(_ string: String?) -> Unicode.Scalar? {
  // If the string has multiple scalars, try normalizing with NFC
  guard let string, !string.isEmpty,
        let value = Unicode.Scalar(string) ?? Unicode.Scalar(string.precomposedStringWithCanonicalMapping) else {
    return nil
  }
  switch value.properties.generalCategory {
  case .control, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator:
    return nil
  default: return value
  }
}


extension Unicode.Scalar {
  /// Whether this character may be invisible. When displaying as a shortcut,
  /// fall back to the Unicode code point if a name or symbol is unavailable.
  var isInvisibleKey: Bool {
    properties.generalCategory == .spaceSeparator || properties.generalCategory == .format ||
      properties.isDefaultIgnorableCodePoint
  }
}


/// A key stroke with modifiers. This is the canonical representation used in keyboard shortcuts.
/// - Seealso: `KeyPress` for translating from AppKit events, `MPVKey` for translating from/to mpv notations.
struct KeyStroke: Hashable {
  enum Key: Hashable {
    case char(Unicode.Scalar)
    case named(Name)
  }

  enum Name: CaseIterable {
    // Keyboard
    case returnKey, tab
    case backspace, forwardDelete, insert
    case home, end, pageUp, pageDown
    case escape, printScreen
    case rightArrow, leftArrow, downArrow, upArrow
    case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12
    case f13, f14, f15, f16, f17, f18, f19, f20, f21, f22, f23, f24

    // Numeric keypad
    case keypad0, keypad1, keypad2, keypad3, keypad4, keypad5, keypad6, keypad7, keypad8, keypad9
    case keypadDelete, keypadDecimal, keypadInsert
    case keypadHome, keypadEnd, keypadPageUp, keypadPageDown
    case keypadRight, keypadBegin, keypadLeft, keypadDown, keypadUp
    case keypadEnter
    case keypadPlus, keypadMinus, keypadMultiply, keypadDivide

    // Media and system
    case power, menu
    case mediaPlay, mediaPause, playPause, stop
    case fastForward, rewind, nextTrack, previousTrack
    case volumeUp, volumeDown, mute
    case browserHome, browser, mail, favorites, search
    case sleep, cancel
    case record, channelUp, channelDown
    case playOnly, pauseOnly
    case goBack, goForward
    case tools, zoomIn, zoomOut, closeWindow

    // Mouse
    case leftMouseButton, middleMouseButton, rightMouseButton
    case scrollUp, scrollDown, scrollLeft, scrollRight
    case mouseBack, mouseForward
    case mouseButton9, mouseButton10, mouseButton11
    case mouseButton12, mouseButton13, mouseButton14, mouseButton15
    case mouseButton16, mouseButton17, mouseButton18, mouseButton19
    case leftDoubleClick, middleDoubleClick, rightDoubleClick
    case mouseMove, mouseExit, mouseEnter

    // Tablet
    case stylusTip, stylusButton1, stylusButton2, stylusButton3

    // Game controller
    case gamepadActionDown, gamepadActionRight, gamepadActionLeft, gamepadActionUp
    case gamepadBack, gamepadMenu, gamepadStart
    case leftShoulder, rightShoulder, leftTrigger, rightTrigger
    case leftStick, rightStick
    case dPadUp, dPadDown, dPadLeft, dPadRight
    case leftStickUp, leftStickDown, leftStickLeft, leftStickRight
    case rightStickUp, rightStickDown, rightStickLeft, rightStickRight

    var isKeypad: Bool {
      switch self {
      case .keypad0, .keypad1, .keypad2, .keypad3, .keypad4,
          .keypad5, .keypad6, .keypad7, .keypad8, .keypad9,
          .keypadDelete, .keypadDecimal, .keypadInsert, .keypadHome, .keypadBegin, .keypadEnd,
          .keypadPageUp, .keypadUp, .keypadPageDown, .keypadLeft, .keypadRight, .keypadDown,
          .keypadEnter, .keypadPlus, .keypadMinus, .keypadMultiply, .keypadDivide:
        return true
      default:
        return false
      }
    }
  }

  typealias Flags = NSEvent.ModifierFlags

  private static let supportedModifiers: Flags = [.control, .option, .shift, .command]

  let key: Key
  let modifiers: Flags

  init(_ key: Name, modifiers: Flags = []) {
    self.key = .named(key)
    self.modifiers = modifiers.intersection(Self.supportedModifiers)
  }

  init?(character: String?, modifiers: Flags = []) {
    guard var scalar = charFromString(character) else {
      return nil
    }
    var flags = modifiers.intersection(Self.supportedModifiers)
    // Transform Shift + character to uppercase if available
    if flags.contains(.shift), scalar.isASCII, scalar.properties.isAlphabetic {
      scalar = Unicode.Scalar(scalar.properties.uppercaseMapping)!
      flags.remove(.shift)
    }
    self.key = .char(scalar)
    self.modifiers = flags
  }

  init?(keyEquivalent character: String, modifiers: Flags) {
    if let key = Name.fromKeyEquivalent[character] {
      self.init(key, modifiers: modifiers)
    } else {
      self.init(character: character, modifiers: modifiers)
    }
  }

  var keyEquivalent: (key: String, modifiers: Flags)? {
    switch key {
    case .char(let scalar): return (String(scalar), modifiers)
    case .named(let key): return Name.toKeyEquivalent[key].map { ($0, modifiers) }
    }
  }

  var displayName: String {
    var flags = modifiers
    let label: String
    let modifierSymbols: [(Flags, String)] = [
      (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")
    ]

    switch key {
    case .named(let key):
      label = key.displayName
    case .char(" "), .char("\u{3000}"):
      label = "␣"
    case .char(let scalar) where scalar.isInvisibleKey:
      label = scalar.properties.name?.capitalized ?? String(format: "U+%04X", scalar.value)
    case .char(let scalar) where scalar.isASCII:
      if scalar.properties.isUppercase { flags.insert(.shift) }
      label = String(scalar).uppercased()
    case .char(let scalar):
      label = String(scalar)
    }
    let prefix = modifierSymbols.compactMap { flags.contains($0.0) ? $0.1 : nil }.joined()
    return prefix + label
  }

  var isKeypad: Bool {
    guard case .named(let key) = key else { return false }
    return key.isKeypad
  }

  func hash(into hasher: inout Hasher) {
    hasher.combine(key)
    hasher.combine(modifiers.rawValue)
  }
}

// MARK: - AppKit event handling

/// Converts an NSEvent to a `KeyStroke`.
struct KeyPress {
  let stroke: KeyStroke
  /// When the event contains a keypad key (e.g. Meta+KP3),
  /// this is the corresponding non-keypad `KeyStroke` (Mata+3).
  let keypadFallbackStroke: KeyStroke?

  init?(_ event: NSEvent) {
    guard event.type == .keyDown || event.type == .keyUp else { return nil }

    let flags = event.modifierFlags
    // AppKit has already applied Shift to printable characters.
    let textFlags = flags.subtracting(.shift)

    if let name = keyCodeToName[Int(event.keyCode)] {
      stroke = KeyStroke(name, modifiers: flags)
      if name.isKeypad, name != .keypadEnter {
        keypadFallbackStroke = KeyStroke(character: event.charactersIgnoringModifiers, modifiers: textFlags)
      } else {
        keypadFallbackStroke = nil
      }
    } else if let ks = KeyStroke(character: event.charactersIgnoringModifiers, modifiers: textFlags) {
      stroke = ks
      keypadFallbackStroke = nil
    } else {
      return nil
    }
  }
}

// MARK: - Key names and code lookups

fileprivate let keyCodeToName: [Int: KeyStroke.Name] = [
  // Editing and navigation
  kVK_Return: .returnKey, kVK_Tab: .tab, kVK_Escape: .escape,
  kVK_Delete: .backspace, kVK_ForwardDelete: .forwardDelete, kVK_Help: .insert,
  kVK_Home: .home, kVK_End: .end, kVK_PageUp: .pageUp, kVK_PageDown: .pageDown,
  kVK_LeftArrow: .leftArrow, kVK_RightArrow: .rightArrow,
  kVK_UpArrow: .upArrow, kVK_DownArrow: .downArrow,

  // Function keys
  kVK_F1: .f1, kVK_F2: .f2, kVK_F3: .f3, kVK_F4: .f4,
  kVK_F5: .f5, kVK_F6: .f6, kVK_F7: .f7, kVK_F8: .f8,
  kVK_F9: .f9, kVK_F10: .f10, kVK_F11: .f11, kVK_F12: .f12,
  kVK_F13: .f13, kVK_F14: .f14, kVK_F15: .f15, kVK_F16: .f16,
  kVK_F17: .f17, kVK_F18: .f18, kVK_F19: .f19, kVK_F20: .f20,

  // Numeric keypad
  kVK_ANSI_Keypad0: .keypad0, kVK_ANSI_Keypad1: .keypad1,
  kVK_ANSI_Keypad2: .keypad2, kVK_ANSI_Keypad3: .keypad3,
  kVK_ANSI_Keypad4: .keypad4, kVK_ANSI_Keypad5: .keypad5,
  kVK_ANSI_Keypad6: .keypad6, kVK_ANSI_Keypad7: .keypad7,
  kVK_ANSI_Keypad8: .keypad8, kVK_ANSI_Keypad9: .keypad9,
  kVK_ANSI_KeypadDecimal: .keypadDecimal, kVK_ANSI_KeypadEnter: .keypadEnter,
  kVK_ANSI_KeypadPlus: .keypadPlus, kVK_ANSI_KeypadMinus: .keypadMinus,
  kVK_ANSI_KeypadMultiply: .keypadMultiply, kVK_ANSI_KeypadDivide: .keypadDivide,

  // Media and system
  kVK_VolumeUp: .volumeUp, kVK_VolumeDown: .volumeDown, kVK_Mute: .mute,
  0x7f: .power
]

private extension KeyStroke.Name {
  static let toKeyEquivalent: [Self: String] = {
    let codes: [Self: Int] = [
      .returnKey: NSCarriageReturnCharacter, .tab: NSTabCharacter, .escape: 0x1b,
      .backspace: NSBackspaceCharacter, .forwardDelete: NSDeleteCharacter, .insert: NSInsertFunctionKey,
      .leftArrow: NSLeftArrowFunctionKey, .rightArrow: NSRightArrowFunctionKey,
      .downArrow: NSDownArrowFunctionKey, .upArrow: NSUpArrowFunctionKey,
      .home: NSHomeFunctionKey, .end: NSEndFunctionKey, .printScreen: NSPrintFunctionKey,
      .pageUp: NSPageUpFunctionKey, .pageDown: NSPageDownFunctionKey
    ]
    var characters = codes.mapValues { String(Unicode.Scalar($0)!) }
    let functionKeys: [Self] = [
      .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12,
      .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20, .f21, .f22, .f23, .f24
    ]
    for (offset, key) in functionKeys.enumerated() {
      characters[key] = String(Unicode.Scalar(NSF1FunctionKey + offset)!)
    }
    return characters
  }()

  static let fromKeyEquivalent: [String: Self] = {
    var keys = Dictionary(uniqueKeysWithValues: toKeyEquivalent.map { ($0.value, $0.key) })
    // Saved filters can also contain characters recorded directly from NSEvent.
    keys[String(Unicode.Scalar(NSDeleteFunctionKey)!)] = .forwardDelete
    keys[String(Unicode.Scalar(NSBackTabCharacter)!)] = .tab
    keys[String(Unicode.Scalar(NSEnterCharacter)!)] = .keypadEnter
    return keys
  }()

  var displayName: String {
    let label: String
    switch self {
    case .returnKey: return "↩︎"
    case .tab: return "⇥"
    case .backspace: return "⌫"
    case .forwardDelete, .keypadDelete: label = "⌦"
    case .insert, .keypadInsert: label = ui.localized("insert")
    case .home, .keypadHome: label = "↖︎"
    case .end, .keypadEnd: label = "↘︎"
    case .pageUp, .keypadPageUp: label = "⇞"
    case .pageDown, .keypadPageDown: label = "⇟"
    case .escape: return "⎋"
    case .printScreen: return ui.localized("print_screen")
    case .rightArrow, .keypadRight: label = "→"
    case .leftArrow, .keypadLeft: label = "←"
    case .downArrow, .keypadDown: label = "↓"
    case .upArrow, .keypadUp: label = "↑"
    case .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12,
         .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20, .f21, .f22, .f23, .f24:
      return String(describing: self).uppercased()

    // Numeric keypad
    case .keypad0: label = "0"
    case .keypad1: label = "1"
    case .keypad2: label = "2"
    case .keypad3: label = "3"
    case .keypad4: label = "4"
    case .keypad5: label = "5"
    case .keypad6: label = "6"
    case .keypad7: label = "7"
    case .keypad8: label = "8"
    case .keypad9: label = "9"
    case .keypadDecimal: return ui.localized("keypad.decimal")
    case .keypadEnter: return ui.localized("keypad.enter")
    case .keypadPlus: label = "+"
    case .keypadMinus: label = "-"
    case .keypadMultiply: label = "*"
    case .keypadDivide: label = "/"
    case .keypadBegin: return ui.localized("keypad.begin")

    // Media and system
    case .power: return ui.localized("power")
    case .menu: return "Menu"
    case .mediaPlay: return ui.localized("media.play")
    case .mediaPause: return ui.localized("media.pause")
    case .playPause: return ui.localized("media.play_pause")
    case .playOnly: return ui.localized("media.play_only")
    case .pauseOnly: return ui.localized("media.pause_only")
    case .stop: return ui.localized("media.stop")
    case .fastForward: return ui.localized("media.fast_forward")
    case .rewind: return ui.localized("media.rewind")
    case .nextTrack: return ui.localized("media.next_track")
    case .previousTrack: return ui.localized("media.previous_track")
    case .volumeUp: return ui.localized("media.volume_up")
    case .volumeDown: return ui.localized("media.volume_down")
    case .mute: return ui.localized("media.mute")
    case .browserHome: return "Browser Home"
    case .browser: return "Browser"
    case .mail: return "Mail"
    case .favorites: return "Favorites"
    case .search: return "Search"
    case .sleep: return "Sleep"
    case .cancel: return "Cancel"
    case .record: return "Record"
    case .channelUp: return "Channel Up"
    case .channelDown: return "Channel Down"
    case .goBack: return "Back"
    case .goForward: return "Forward"
    case .tools: return "Tools"
    case .zoomIn: return "Zoom In"
    case .zoomOut: return "Zoom Out"
    case .closeWindow: return ui.localized("close_window")

    // Mouse
    case .leftMouseButton: return ui.localized("mouse.left")
    case .middleMouseButton: return ui.localized("mouse.middle")
    case .rightMouseButton: return ui.localized("mouse.right")
    case .scrollUp: return ui.localized("mouse.scroll_up")
    case .scrollDown: return ui.localized("mouse.scroll_down")
    case .scrollLeft: return ui.localized("mouse.scroll_left")
    case .scrollRight: return ui.localized("mouse.scroll_right")
    case .mouseBack: return ui.localized("mouse.back")
    case .mouseForward: return ui.localized("mouse.forward")
    case .mouseButton9: return "Mouse Button 9"
    case .mouseButton10: return "Mouse Button 10"
    case .mouseButton11: return "Mouse Button 11"
    case .mouseButton12: return "Mouse Button 12"
    case .mouseButton13: return "Mouse Button 13"
    case .mouseButton14: return "Mouse Button 14"
    case .mouseButton15: return "Mouse Button 15"
    case .mouseButton16: return "Mouse Button 16"
    case .mouseButton17: return "Mouse Button 17"
    case .mouseButton18: return "Mouse Button 18"
    case .mouseButton19: return "Mouse Button 19"
    case .leftDoubleClick: return ui.localized("mouse.left_double")
    case .middleDoubleClick: return ui.localized("mouse.middle_double")
    case .rightDoubleClick: return ui.localized("mouse.right_double")
    case .mouseMove: return "Mouse Move"
    case .mouseExit: return "Mouse Exit"
    case .mouseEnter: return "Mouse Enter"

    // Tablet
    case .stylusTip: return "Stylus Tip"
    case .stylusButton1: return "Stylus Button 1"
    case .stylusButton2: return "Stylus Button 2"
    case .stylusButton3: return "Stylus Button 3"

    // Game controller
    case .gamepadActionDown: return "Gamepad Action ↓"
    case .gamepadActionRight: return "Gamepad Action →"
    case .gamepadActionLeft: return "Gamepad Action ←"
    case .gamepadActionUp: return "Gamepad Action ↑"
    case .gamepadBack: return "Gamepad Back"
    case .gamepadMenu: return "Gamepad Menu"
    case .gamepadStart: return "Gamepad Start"
    case .leftShoulder: return "Left Shoulder"
    case .rightShoulder: return "Right Shoulder"
    case .leftTrigger: return "Left Trigger"
    case .rightTrigger: return "Right Trigger"
    case .leftStick: return "Left Stick"
    case .rightStick: return "Right Stick"
    case .dPadUp: return "D-Pad ↑"
    case .dPadDown: return "D-Pad ↓"
    case .dPadLeft: return "D-Pad ←"
    case .dPadRight: return "D-Pad →"
    case .leftStickUp: return "Left Stick ↑"
    case .leftStickDown: return "Left Stick ↓"
    case .leftStickLeft: return "Left Stick ←"
    case .leftStickRight: return "Left Stick →"
    case .rightStickUp: return "Right Stick ↑"
    case .rightStickDown: return "Right Stick ↓"
    case .rightStickLeft: return "Right Stick ←"
    case .rightStickRight: return "Right Stick →"
    }
    guard isKeypad else { return label }
    return ui.localized("keypad.key", label)
  }
}
