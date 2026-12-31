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
      self.init(character: character, modifiers: modifiers.subtracting(.shift))
    }
  }

  var keyEquivalent: (key: String, modifiers: Flags)? {
    switch key {
    case .char(let scalar): return (String(scalar), modifiers)
    case .named(let key): return Name.toKeyEquivalent[key].map { ($0, modifiers) }
    }
  }

  var displayName: NSAttributedString {
    var flags = modifiers
    let label: NSAttributedString
    let modifierSymbols: [(Flags, String)] = [
      (.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")
    ]

    switch key {
    case .named(let key):
      label = key.displayName
    case .char(" "), .char("\u{3000}"):
      label = NSAttributedString(string: "␣")
    case .char(let scalar) where scalar.isInvisibleKey:
      let name = scalar.properties.name?.capitalized ?? String(format: "U+%04X", scalar.value)
      label = NSAttributedString(string: name)
    case .char(let scalar) where scalar.isASCII:
      if scalar.properties.isUppercase { flags.insert(.shift) }
      label = NSAttributedString(string: String(scalar).uppercased())
    case .char(let scalar):
      label = NSAttributedString(string: String(scalar))
    }
    guard !flags.isEmpty else { return label }
    let prefix = modifierSymbols.compactMap { flags.contains($0.0) ? $0.1 : nil }.joined()
    let result = NSMutableAttributedString(string: prefix)
    result.append(label)
    return result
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
  /// Used only when the primary stroke has no binding: the corresponding non-keypad
  /// key for keypad input, or the physical QWERTY letter for Hangul input.
  let fallbackStroke: KeyStroke?

  init?(_ event: NSEvent) {
    guard event.type == .keyDown || event.type == .keyUp else { return nil }

    let flags = event.modifierFlags
    // AppKit has already applied Shift to printable characters.
    let textFlags = flags.subtracting(.shift)

    if let name = keyCodeToName[Int(event.keyCode)] {
      stroke = KeyStroke(name, modifiers: flags)
      if name.isKeypad, name != .keypadEnter {
        fallbackStroke = KeyStroke(character: event.charactersIgnoringModifiers, modifiers: textFlags)
      } else {
        fallbackStroke = nil
      }
    } else if let ks = KeyStroke(character: event.charactersIgnoringModifiers, modifiers: textFlags) {
      stroke = ks
      // Hangul does not encode letter case. Keep Shift for the QWERTY shortcut.
      if case .char(let scalar) = ks.key, isHangul(scalar),
         let letter = qwertyLetters[Int(event.keyCode)] {
        fallbackStroke = KeyStroke(character: letter, modifiers: flags)
      } else {
        fallbackStroke = nil
      }
    } else {
      return nil
    }
  }
}

// MARK: - Key names and code lookups

fileprivate func isHangul(_ scalar: Unicode.Scalar) -> Bool {
  switch scalar.value {
  case 0x1100...0x11FF, 0x3131...0x318E, 0xAC00...0xD7A3: // Jamo, compatibility jamo, syllables
    return true
  default:
    return false
  }
}

fileprivate let qwertyLetters: [Int: String] = [
  kVK_ANSI_Q: "q", kVK_ANSI_W: "w", kVK_ANSI_E: "e", kVK_ANSI_R: "r", kVK_ANSI_T: "t",
  kVK_ANSI_Y: "y", kVK_ANSI_U: "u", kVK_ANSI_I: "i", kVK_ANSI_O: "o", kVK_ANSI_P: "p",
  kVK_ANSI_A: "a", kVK_ANSI_S: "s", kVK_ANSI_D: "d", kVK_ANSI_F: "f", kVK_ANSI_G: "g",
  kVK_ANSI_H: "h", kVK_ANSI_J: "j", kVK_ANSI_K: "k", kVK_ANSI_L: "l",
  kVK_ANSI_Z: "z", kVK_ANSI_X: "x", kVK_ANSI_C: "c", kVK_ANSI_V: "v", kVK_ANSI_B: "b",
  kVK_ANSI_N: "n", kVK_ANSI_M: "m"
]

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

  var displayName: NSAttributedString {
    func symbol(_ name: String, _ description: String) -> NSAttributedString {
      guard let image = NSImage(systemSymbolName: name, accessibilityDescription: description) else {
        return NSAttributedString(string: description)
      }
      let attachment = NSTextAttachment()
      attachment.image = image
      return NSAttributedString(attachment: attachment)
    }

    let label: String
    switch self {
    case .returnKey: label = "↩︎"
    case .tab: label = "⇥"
    case .backspace: label = "⌫"
    case .forwardDelete, .keypadDelete: label = "⌦"
    case .insert, .keypadInsert: label = ui.localized("insert")
    case .home, .keypadHome: label = "↖︎"
    case .end, .keypadEnd: label = "↘︎"
    case .pageUp, .keypadPageUp: label = "⇞"
    case .pageDown, .keypadPageDown: label = "⇟"
    case .escape: label = "⎋"
    case .printScreen: return symbol("camera.viewfinder", "Print Screen")
    case .rightArrow, .keypadRight: label = "→"
    case .leftArrow, .keypadLeft: label = "←"
    case .downArrow, .keypadDown: label = "↓"
    case .upArrow, .keypadUp: label = "↑"
    case .f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12,
         .f13, .f14, .f15, .f16, .f17, .f18, .f19, .f20, .f21, .f22, .f23, .f24:
      label = String(describing: self).uppercased()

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
    case .keypadDecimal: return NSAttributedString(string: ui.localized("keypad.decimal"))
    case .keypadEnter: return NSAttributedString(string: ui.localized("keypad.enter"))
    case .keypadPlus: label = "+"
    case .keypadMinus: label = "-"
    case .keypadMultiply: label = "*"
    case .keypadDivide: label = "/"
    case .keypadBegin: return NSAttributedString(string: ui.localized("keypad.begin"))

    // Media and system
    case .power: return symbol("power", "Power")
    case .menu: return symbol("line.3.horizontal", "Menu")
    case .mediaPlay: return symbol("play.fill", "Play")
    case .mediaPause: return symbol("pause.fill", "Pause")
    case .playPause: return symbol("playpause.fill", "Play/Pause")
    case .playOnly: return symbol("play.circle", "Play Only")
    case .pauseOnly: return symbol("pause.circle", "Pause Only")
    case .stop: return symbol("stop.fill", "Stop")
    case .fastForward: return symbol("forward.fill", "Fast-Forward")
    case .rewind: return symbol("backward.fill", "Rewind")
    case .nextTrack: return symbol("forward.end.fill", "Next Track")
    case .previousTrack: return symbol("backward.end.fill", "Previous Track")
    case .volumeUp: return symbol("speaker.wave.3.fill", "Volume Up")
    case .volumeDown: return symbol("speaker.wave.1.fill", "Volume Down")
    case .mute: return symbol("speaker.slash.fill", "Mute")
    case .browserHome: return symbol("house", "Browser Home")
    case .browser: return symbol("globe", "Browser")
    case .mail: return symbol("envelope", "Mail")
    case .favorites: return symbol("star", "Favorites")
    case .search: return symbol("magnifyingglass", "Search")
    case .sleep: return symbol("powersleep", "Sleep")
    case .cancel: return symbol("xmark.circle", "Cancel")
    case .record: return symbol("record.circle", "Record")
    case .channelUp: label = "Channel Up"
    case .channelDown: label = "Channel Down"
    case .goBack: return symbol("chevron.left", "Back")
    case .goForward: return symbol("chevron.right", "Forward")
    case .tools: return symbol("wrench.and.screwdriver", "Tools")
    case .zoomIn: return symbol("plus.magnifyingglass", "Zoom In")
    case .zoomOut: return symbol("minus.magnifyingglass", "Zoom Out")
    case .closeWindow: label = "Close Window"

    // Mouse
    case .leftMouseButton: label = "Left Click"
    case .middleMouseButton: label = "Middle Click"
    case .rightMouseButton: label = "Right Click"
    case .scrollUp: label = "Scroll Up"
    case .scrollDown: label = "Scroll Down"
    case .scrollLeft: label = "Scroll Left"
    case .scrollRight: label = "Scroll Right"
    case .mouseBack: label = ui.localized("mouse.back")
    case .mouseForward: label = ui.localized("mouse.forward")
    case .mouseButton9: label = "Mouse Button 9"
    case .mouseButton10: label = "Mouse Button 10"
    case .mouseButton11: label = "Mouse Button 11"
    case .mouseButton12: label = "Mouse Button 12"
    case .mouseButton13: label = "Mouse Button 13"
    case .mouseButton14: label = "Mouse Button 14"
    case .mouseButton15: label = "Mouse Button 15"
    case .mouseButton16: label = "Mouse Button 16"
    case .mouseButton17: label = "Mouse Button 17"
    case .mouseButton18: label = "Mouse Button 18"
    case .mouseButton19: label = "Mouse Button 19"
    case .leftDoubleClick: label = "Left Double-Click"
    case .middleDoubleClick: label = "Middle Double-Click"
    case .rightDoubleClick: label = "Right Double-Click"
    case .mouseMove: label = "Mouse Move"
    case .mouseExit: label = "Mouse Exit"
    case .mouseEnter: label = "Mouse Enter"

    // Tablet
    case .stylusTip: return symbol("pencil.tip", "Stylus Tip")
    case .stylusButton1: label = "Stylus Button 1"
    case .stylusButton2: label = "Stylus Button 2"
    case .stylusButton3: label = "Stylus Button 3"

    // Game controller
    case .gamepadActionDown: return symbol("circle.grid.cross.down.filled", "Gamepad Action Down")
    case .gamepadActionRight: return symbol("circle.grid.cross.right.filled", "Gamepad Action Right")
    case .gamepadActionLeft: return symbol("circle.grid.cross.left.filled", "Gamepad Action Left")
    case .gamepadActionUp: return symbol("circle.grid.cross.up.filled", "Gamepad Action Up")
    case .gamepadBack: return symbol("rectangle.on.rectangle.circle", "Gamepad Back")
    case .gamepadMenu: return symbol("house.circle", "Gamepad Menu")
    case .gamepadStart: return symbol("line.3.horizontal.circle", "Gamepad Start")
    case .leftShoulder: return symbol("l1.rectangle.roundedbottom", "Left Shoulder")
    case .rightShoulder: return symbol("r1.rectangle.roundedbottom", "Right Shoulder")
    case .leftTrigger: return symbol("l2.rectangle.roundedtop", "Left Trigger")
    case .rightTrigger: return symbol("r2.rectangle.roundedtop", "Right Trigger")
    case .leftStick: return symbol("l.joystick.press.down", "Left Stick Press")
    case .rightStick: return symbol("r.joystick.press.down", "Right Stick Press")
    case .dPadUp: return symbol("dpad.up.filled", "D-Pad Up")
    case .dPadDown: return symbol("dpad.down.filled", "D-Pad Down")
    case .dPadLeft: return symbol("dpad.left.filled", "D-Pad Left")
    case .dPadRight: return symbol("dpad.right.filled", "D-Pad Right")
    case .leftStickUp: return symbol("l.joystick.tilt.up", "Left Stick Up")
    case .leftStickDown: return symbol("l.joystick.tilt.down", "Left Stick Down")
    case .leftStickLeft: return symbol("l.joystick.tilt.left", "Left Stick Left")
    case .leftStickRight: return symbol("l.joystick.tilt.right", "Left Stick Right")
    case .rightStickUp: return symbol("r.joystick.tilt.up", "Right Stick Up")
    case .rightStickDown: return symbol("r.joystick.tilt.down", "Right Stick Down")
    case .rightStickLeft: return symbol("r.joystick.tilt.left", "Right Stick Left")
    case .rightStickRight: return symbol("r.joystick.tilt.right", "Right Stick Right")
    }
    return NSAttributedString(string: isKeypad ? ui.localized("keypad.key", label) : label)
  }
}
