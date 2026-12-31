//
//  MPVKey.swift
//  iina
//
//  Created by Hechen Li on 2026-12-24.
//  Copyright © 2026 lhc. All rights reserved.
//


/// An input.conf key and its parsed `KeyStroke`.
/// The original key is preserved for editing and saving.
struct MPVKey {
  let raw: String
  let stroke: KeyStroke?

  init(_ raw: String) {
    self.raw = raw
    stroke = Self.stroke(from: raw)
  }

  var normalized: String { stroke.map(Self.string(for:)) ?? raw }

  private static let modifierName: [(KeyStroke.Flags, String)] = [
    (.shift, "Shift"), (.control, "Ctrl"), (.option, "Alt"), (.command, "Meta")
  ]

  private static let mpvKeyToStrokeName: [String: KeyStroke.Name] = {
    var keys = Dictionary(uniqueKeysWithValues: KeyStroke.Name.allCases.map { (mpvName(of: $0), $0) })

    // mpv accepts these older names on input but never emits them.
    keys["XF86_PAUSE"] = .mediaPause
    keys["XF86_STOP"] = .stop
    keys["XF86_PREV"] = .previousTrack
    keys["XF86_NEXT"] = .nextTrack
    keys["AXIS_UP"] = .scrollUp
    keys["AXIS_DOWN"] = .scrollDown
    keys["AXIS_LEFT"] = .scrollLeft
    keys["AXIS_RIGHT"] = .scrollRight
    let buttons: [KeyStroke.Name] = [
      .leftMouseButton, .middleMouseButton, .rightMouseButton, .scrollUp, .scrollDown,
      .scrollLeft, .scrollRight, .mouseBack, .mouseForward, .mouseButton9, .mouseButton10,
      .mouseButton11, .mouseButton12, .mouseButton13, .mouseButton14, .mouseButton15,
      .mouseButton16, .mouseButton17, .mouseButton18, .mouseButton19
    ]
    for (number, key) in buttons.enumerated() {
      keys["MOUSE_BTN\(number)"] = key
    }
    keys["MOUSE_BTN0_DBL"] = .leftDoubleClick
    keys["MOUSE_BTN1_DBL"] = .middleDoubleClick
    keys["MOUSE_BTN2_DBL"] = .rightDoubleClick
    return keys
  }()

  static func stroke(from token: String) -> KeyStroke? {
    var rest = token[...]
    var flags: KeyStroke.Flags = []

    // Need to handle cases like 'Ctrl++'
    while rest != "+", let separator = rest.unicodeScalars.firstIndex(of: "+") {
      let modifier = rest[..<separator].lowercased()
      guard let (flag, _) = modifierName.first(where: { $0.1.lowercased() == modifier }) else { return nil }
      flags.insert(flag)
      rest = rest[rest.unicodeScalars.index(after: separator)...]
    }

    func keyStroke(_ character: String) -> KeyStroke? {
      let keepShift = rest == "+" || ("a"..."z").contains(character)
      return KeyStroke(character: character, modifiers: keepShift ? flags : flags.subtracting(.shift))
    }

    if let stroke = keyStroke(String(rest)) {
      return stroke
    }
    if rest.hasPrefix("0x"), let code = UInt32(rest.dropFirst(2), radix: 16),
       let scalar = Unicode.Scalar(code) {
      return keyStroke(String(scalar))
    }
    guard rest.utf8.allSatisfy({ $0 < 128 }) else { return nil }

    let name = rest.uppercased()
    switch name {
    case "SPACE": return keyStroke(" ")
    case "IDEOGRAPHIC_SPACE": return keyStroke("\u{3000}")
    case "SHARP": return keyStroke("#")
    default:
      guard let key = mpvKeyToStrokeName[name] else { return nil }
      return KeyStroke(key, modifiers: flags)
    }
  }

  static func string(for stroke: KeyStroke) -> String {
    let keyName = switch stroke.key {
    case .char(" "):
      "SPACE"
    case .char("\u{3000}"):
      "IDEOGRAPHIC_SPACE"
    case .char("#"):
      "SHARP"
    case .char(let scalar) where scalar.isInvisibleKey:
      "0x" + String(scalar.value, radix: 16, uppercase: true)
    case .char(let scalar):
      String(scalar)
    case .named(let key):
      mpvName(of: key)
    }
    let modifiers = modifierName.compactMap { stroke.modifiers.contains($0.0) ? $0.1 : nil }
    return (modifiers + [keyName]).joined(separator: "+")
  }

  private static func mpvName(of key: KeyStroke.Name) -> String {
    switch key {
    case .returnKey: return "ENTER"
    case .tab: return "TAB"
    case .backspace: return "BS"
    case .forwardDelete: return "DEL"
    case .insert: return "INS"
    case .home: return "HOME"
    case .end: return "END"
    case .pageUp: return "PGUP"
    case .pageDown: return "PGDWN"
    case .escape: return "ESC"
    case .printScreen: return "PRINT"
    case .rightArrow: return "RIGHT"
    case .leftArrow: return "LEFT"
    case .downArrow: return "DOWN"
    case .upArrow: return "UP"
    case .f1: return "F1"
    case .f2: return "F2"
    case .f3: return "F3"
    case .f4: return "F4"
    case .f5: return "F5"
    case .f6: return "F6"
    case .f7: return "F7"
    case .f8: return "F8"
    case .f9: return "F9"
    case .f10: return "F10"
    case .f11: return "F11"
    case .f12: return "F12"
    case .f13: return "F13"
    case .f14: return "F14"
    case .f15: return "F15"
    case .f16: return "F16"
    case .f17: return "F17"
    case .f18: return "F18"
    case .f19: return "F19"
    case .f20: return "F20"
    case .f21: return "F21"
    case .f22: return "F22"
    case .f23: return "F23"
    case .f24: return "F24"
    case .keypad0: return "KP0"
    case .keypad1: return "KP1"
    case .keypad2: return "KP2"
    case .keypad3: return "KP3"
    case .keypad4: return "KP4"
    case .keypad5: return "KP5"
    case .keypad6: return "KP6"
    case .keypad7: return "KP7"
    case .keypad8: return "KP8"
    case .keypad9: return "KP9"
    case .keypadDelete: return "KP_DEL"
    case .keypadDecimal: return "KP_DEC"
    case .keypadInsert: return "KP_INS"
    case .keypadHome: return "KP_HOME"
    case .keypadEnd: return "KP_END"
    case .keypadPageUp: return "KP_PGUP"
    case .keypadPageDown: return "KP_PGDWN"
    case .keypadRight: return "KP_RIGHT"
    case .keypadBegin: return "KP_BEGIN"
    case .keypadLeft: return "KP_LEFT"
    case .keypadDown: return "KP_DOWN"
    case .keypadUp: return "KP_UP"
    case .keypadEnter: return "KP_ENTER"
    case .keypadPlus: return "KP_ADD"
    case .keypadMinus: return "KP_SUBTRACT"
    case .keypadMultiply: return "KP_MULTIPLY"
    case .keypadDivide: return "KP_DIVIDE"
    case .power: return "POWER"
    case .menu: return "MENU"
    case .mediaPlay: return "PLAY"
    case .mediaPause: return "PAUSE"
    case .playPause: return "PLAYPAUSE"
    case .stop: return "STOP"
    case .fastForward: return "FORWARD"
    case .rewind: return "REWIND"
    case .nextTrack: return "NEXT"
    case .previousTrack: return "PREV"
    case .volumeUp: return "VOLUME_UP"
    case .volumeDown: return "VOLUME_DOWN"
    case .mute: return "MUTE"
    case .browserHome: return "HOMEPAGE"
    case .browser: return "WWW"
    case .mail: return "MAIL"
    case .favorites: return "FAVORITES"
    case .search: return "SEARCH"
    case .sleep: return "SLEEP"
    case .cancel: return "CANCEL"
    case .record: return "RECORD"
    case .channelUp: return "CHANNEL_UP"
    case .channelDown: return "CHANNEL_DOWN"
    case .playOnly: return "PLAYONLY"
    case .pauseOnly: return "PAUSEONLY"
    case .goBack: return "GO_BACK"
    case .goForward: return "GO_FORWARD"
    case .tools: return "TOOLS"
    case .zoomIn: return "ZOOMIN"
    case .zoomOut: return "ZOOMOUT"
    case .closeWindow: return "CLOSE_WIN"
    case .leftMouseButton: return "MBTN_LEFT"
    case .middleMouseButton: return "MBTN_MID"
    case .rightMouseButton: return "MBTN_RIGHT"
    case .scrollUp: return "WHEEL_UP"
    case .scrollDown: return "WHEEL_DOWN"
    case .scrollLeft: return "WHEEL_LEFT"
    case .scrollRight: return "WHEEL_RIGHT"
    case .mouseBack: return "MBTN_BACK"
    case .mouseForward: return "MBTN_FORWARD"
    case .mouseButton9: return "MBTN9"
    case .mouseButton10: return "MBTN10"
    case .mouseButton11: return "MBTN11"
    case .mouseButton12: return "MBTN12"
    case .mouseButton13: return "MBTN13"
    case .mouseButton14: return "MBTN14"
    case .mouseButton15: return "MBTN15"
    case .mouseButton16: return "MBTN16"
    case .mouseButton17: return "MBTN17"
    case .mouseButton18: return "MBTN18"
    case .mouseButton19: return "MBTN19"
    case .leftDoubleClick: return "MBTN_LEFT_DBL"
    case .middleDoubleClick: return "MBTN_MID_DBL"
    case .rightDoubleClick: return "MBTN_RIGHT_DBL"
    case .mouseMove: return "MOUSE_MOVE"
    case .mouseExit: return "MOUSE_LEAVE"
    case .mouseEnter: return "MOUSE_ENTER"
    case .stylusTip: return "TABLET_TOOL_TIP"
    case .stylusButton1: return "TABLET_TOOL_STYLUS_BTN1"
    case .stylusButton2: return "TABLET_TOOL_STYLUS_BTN2"
    case .stylusButton3: return "TABLET_TOOL_STYLUS_BTN3"
    case .gamepadActionDown: return "GAMEPAD_ACTION_DOWN"
    case .gamepadActionRight: return "GAMEPAD_ACTION_RIGHT"
    case .gamepadActionLeft: return "GAMEPAD_ACTION_LEFT"
    case .gamepadActionUp: return "GAMEPAD_ACTION_UP"
    case .gamepadBack: return "GAMEPAD_BACK"
    case .gamepadMenu: return "GAMEPAD_MENU"
    case .gamepadStart: return "GAMEPAD_START"
    case .leftShoulder: return "GAMEPAD_LEFT_SHOULDER"
    case .rightShoulder: return "GAMEPAD_RIGHT_SHOULDER"
    case .leftTrigger: return "GAMEPAD_LEFT_TRIGGER"
    case .rightTrigger: return "GAMEPAD_RIGHT_TRIGGER"
    case .leftStick: return "GAMEPAD_LEFT_STICK"
    case .rightStick: return "GAMEPAD_RIGHT_STICK"
    case .dPadUp: return "GAMEPAD_DPAD_UP"
    case .dPadDown: return "GAMEPAD_DPAD_DOWN"
    case .dPadLeft: return "GAMEPAD_DPAD_LEFT"
    case .dPadRight: return "GAMEPAD_DPAD_RIGHT"
    case .leftStickUp: return "GAMEPAD_LEFT_STICK_UP"
    case .leftStickDown: return "GAMEPAD_LEFT_STICK_DOWN"
    case .leftStickLeft: return "GAMEPAD_LEFT_STICK_LEFT"
    case .leftStickRight: return "GAMEPAD_LEFT_STICK_RIGHT"
    case .rightStickUp: return "GAMEPAD_RIGHT_STICK_UP"
    case .rightStickDown: return "GAMEPAD_RIGHT_STICK_DOWN"
    case .rightStickLeft: return "GAMEPAD_RIGHT_STICK_LEFT"
    case .rightStickRight: return "GAMEPAD_RIGHT_STICK_RIGHT"
    }
  }
}
