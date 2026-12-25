//
//  JavascriptPluginInputListener.swift
//  iina
//
//  Created by Hechen Li on 6/7/23.
//  Copyright © 2023 lhc. All rights reserved.
//

import Foundation
import JavaScriptCore

class PluginInputManager: NSObject {
  enum Input: Hashable {
    case key(KeyStroke)
    case button(Button)
  }

  enum Button: String {
    case left = "*mouse"
    case right = "*rightMouse"
    case other = "*otherMouse"
  }
  
  enum Event: Int {
    case keyDown = 0
    case keyUp
    case mouseDown
    case mouseUp
    case mouseDrag
  }
  
  struct Priority: RawRepresentable, Comparable {
    typealias RawValue = Int
    var rawValue: RawValue
    
    init(rawValue: Int) {
      self.rawValue = rawValue
    }
    
    static let low = Priority(rawValue: 100)
    static let high = Priority(rawValue: 200)
    
    static func < (lhs: PluginInputManager.Priority, rhs: PluginInputManager.Priority) -> Bool {
      return lhs.rawValue < rhs.rawValue
    }
  }
  
  private struct Listener {
    let callback: JSManagedValue?
    let priority: Priority
    
    func call(withArgs args: [Any]) -> JSValue? {
      return callback?.value.call(withArguments: args)
    }
  }
  
  // { input: { event: listener } }
  private var listeners: [Input: [Event: Listener]] = [:]
  
  func addListener(forInput input: Input, event: Event, callback: JSValue?, priority: Int, owner: Any) {
    if let previousCallback = listeners[input]?.removeValue(forKey: event)?.callback {
      JSContext.current()!.virtualMachine.removeManagedReference(previousCallback, withOwner: owner)
    }
    if let callback, callback.isObject {
      let managed = JSManagedValue(value: callback)!
      listeners[input, default: [:]][event] = Listener(callback: managed, priority: Priority(rawValue: priority))
      JSContext.current()!.virtualMachine.addManagedReference(managed, withOwner: owner)
    }
  }
  
  /// Handle an input event including calling user-installed listeners.
  /// Listeners with priority >= high will be called before the `handler`.
  /// - Parameters:
  ///   - input: the keystroke or mouse button
  ///   - event: the event name (keydown etc)
  ///   - player: the PlayerCore instance
  ///   - arguments: arguments to be passed to user-installed listeners
  ///   - handler: the normal handler for this event in IINA
  ///   - defaultHandler: the fallback handler for this event if it's not handled by the normal handler
  static func handle(input: Input, event: Event, player: PlayerCore,
                     arguments: [Any], handler: (() -> Bool)? = nil, defaultHandler: (() -> Void)? = nil) {
    let listeners = player.plugins.compactMap {
      $0.input.listeners[input]?[event]
    }.sorted(by: { $0.priority > $1.priority })
    
    // call listeners with high priority
    for listener in listeners.filter({ $0.priority >= .high }) {
      let stopPropagation = listener.call(withArgs: arguments)
      if stopPropagation?.toBool() ?? false {
        return
      }
    }
    
    // call the normal handler
    let eventHandled = handler?() ?? false
    
    // call listeners with low priority
    for listener in listeners.filter({ $0.priority < .high }) {
      let stopPropagation = listener.call(withArgs: arguments)
      if stopPropagation?.toBool() ?? false {
        return
      }
    }
    
    if !eventHandled {
      defaultHandler?()
    }
  }
  
}
