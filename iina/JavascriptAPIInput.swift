//
//  JavascriptAPIInput.swift
//  iina
//
//  Created by Hechen Li on 6/1/23.
//  Copyright © 2023 lhc. All rights reserved.
//

import Foundation
import JavaScriptCore


@objc protocol JavascriptAPIInputExportable: JSExport {
  func normalizeKeyCode(_ code: String) -> String
  func getAllKeyBindings() -> JSValue
  func onMouseUp(_ button: String, _ callback: JSValue, _ priority: JSValue)
  func onMouseDown(_ button: String, _ callback: JSValue, _ priority: JSValue)
  func onMouseDrag(_ button: String, _ callback: JSValue, _ priority: JSValue)
  func onKeyDown(_ key: String, _ callback: JSValue , _ priority: JSValue)
  func onKeyUp(_ key: String, _ callback: JSValue, _ priority: JSValue)
}


class JavascriptAPIInput: JavascriptAPI, JavascriptAPIInputExportable {
  func normalizeKeyCode(_ code: String) -> String {
    return MPVKey(code).normalized
  }
  
  func getAllKeyBindings() -> JSValue {
    var keyBindings: [String: [String: Any]] = [:]
    for mapping in PlayerCore.keyBindings.values {
      keyBindings[mapping.normalizedMpvKey] = mapping.toDict()
    }
    return JSValue(object: keyBindings, in: JSContext.current()!)
  }
  
  override func extraSetup() {
    context.evaluateScript("""
    iina.input.PRIORITY_LOW = \(PluginInputManager.Priority.low.rawValue);
    iina.input.PRIORITY_HIGH = \(PluginInputManager.Priority.high.rawValue);
    iina.input.MOUSE = "\(PluginInputManager.Button.left.rawValue)";
    iina.input.RIGHT_MOUSE = "\(PluginInputManager.Button.right.rawValue)";
    iina.input.OTHER_MOUSE = "\(PluginInputManager.Button.other.rawValue)";
    """)
  }
  
  func onKeyDown(_ key: String, _ callback: JSValue, _ priority: JSValue) {
    guard let stroke = MPVKey.stroke(from: key) else { return }
    addListener(.keyDown, .key(stroke), callback, priority)
  }
  
  func onKeyUp(_ key: String,  _ callback: JSValue, _ priority: JSValue) {
    guard let stroke = MPVKey.stroke(from: key) else { return }
    addListener(.keyUp, .key(stroke), callback, priority)
  }
  
  func onMouseUp(_ button: String, _ callback: JSValue, _ priority: JSValue) {
    guard let button = PluginInputManager.Button(rawValue: button) else { return }
    addListener(.mouseUp, .button(button), callback, priority)
  }

  func onMouseDown(_ button: String, _ callback: JSValue, _ priority: JSValue) {
    guard let button = PluginInputManager.Button(rawValue: button) else { return }
    addListener(.mouseDown, .button(button), callback, priority)
  }

  func onMouseDrag(_ button: String, _ callback: JSValue, _ priority: JSValue) {
    guard let button = PluginInputManager.Button(rawValue: button) else { return }
    addListener(.mouseDrag, .button(button), callback, priority)
  }

  fileprivate func addListener(
    _ event: PluginInputManager.Event,
    _ input: PluginInputManager.Input, _ callback: JSValue, _ priority: JSValue
  ) {
    pluginInstance.input.addListener(
      forInput: input,
      event: event,
      callback: callback,
      priority: priority.isNumber ? Int(priority.toInt32()) : PluginInputManager.Priority.low.rawValue,
      owner: self
    )
  }
}


fileprivate extension KeyMapping {
  func toDict() -> [String: Any] {
    return [
      "key": self.normalizedMpvKey,
      "action": self.rawAction,
      "isIINACommand": self.isIINACommand
    ]
  }
}
