//
//  JavascriptPolyfill.swift
//  iina
//
//  Created by Collider LI on 6/3/2020.
//  Copyright © 2020 lhc. All rights reserved.
//

import JavaScriptCore

class JavascriptPolyfill {
  weak var plugin: JavascriptPluginInstance!
  // Plugins can start and clear timers from background threads.
  @Atomic var timers = [String: Timer]()

  init(pluginInstance: JavascriptPluginInstance) {
    self.plugin = pluginInstance
  }

  deinit {
    removeAllTimers()
  }

  func removeAllTimers() {
    let removed = $timers.withLock { timers -> [Timer] in
      defer { timers.removeAll() }
      return Array(timers.values)
    }
    invalidate(removed)
  }

  func removeTimer(identifier: String) {
    guard let timer = $timers.withLock({ $0.removeValue(forKey: identifier) }) else { return }
    invalidate([timer])
  }

  // A timer must be invalidated on the thread of the run loop it was added to.
  private func invalidate(_ timers: [Timer]) {
    if Thread.isMainThread {
      timers.forEach { $0.invalidate() }
    } else {
      DispatchQueue.main.async { timers.forEach { $0.invalidate() } }
    }
  }

  func createTimer(callback: JSValue, ms: Double, repeats : Bool) -> String {
    let timeInterval  = ms/1000.0
    let uuid = NSUUID().uuidString

    // Store the timer before returning its ID, so that it can be cleared right away.
    let timer = Timer(timeInterval: timeInterval,
                      target: self,
                      selector: #selector(self.callJSCallback),
                      userInfo: (uuid, callback, repeats),
                      repeats: repeats)
    $timers.withLock { $0[uuid] = timer }
    // Has no effect if the timer was invalidated in the meantime.
    DispatchQueue.main.async {
      RunLoop.main.add(timer, forMode: .default)
    }
    return uuid
  }

  @objc func callJSCallback(_ timer: Timer) {
    let (uuid, callback, repeats) = timer.userInfo as! (String, JSValue, Bool)
    // The timer may have been cleared from another thread and not invalidated yet.
    let isActive = $timers.withLock { timers -> Bool in
      guard timers[uuid] != nil else { return false }
      if !repeats {
        timers[uuid] = nil
      }
      return true
    }
    guard isActive else { return }
    callback.call(withArguments: nil)
  }

  func register(inContext context: JSContext) {
    let setInterval: @convention(block) (JSValue, Double) -> String = { [unowned self] (callback, ms) in
      return self.createTimer(callback: callback, ms: ms, repeats: true)
    }

    let setTimeout: @convention(block) (JSValue, Double) -> String = { [unowned self] (callback, ms) in
      return self.createTimer(callback: callback, ms: ms, repeats: false)
    }

    let clearInterval: @convention(block) (String) -> () = { [unowned self] identifier in
      self.removeTimer(identifier: identifier)
    }

    let clearTimeout: @convention(block) (String) -> () = { [unowned self] identifier in
      self.removeTimer(identifier: identifier)
    }

    let require: @convention(block) (String) -> Any? = { [unowned self] path in
      let instance = self.plugin!
      let currentPath = instance.currentFile!.deletingLastPathComponent()
      let requiredURL = currentPath.appendingPathComponent(path).standardized
      guard requiredURL.absoluteString.hasPrefix(instance.plugin.root.absoluteString) else {
        return nil
      }
      return [
        "path": requiredURL.path,
        "module": instance.evaluateFile(requiredURL, asModule: true)
      ] as [String: Any?]
    }

    context.setObject(clearInterval, forKeyedSubscript: "clearInterval" as NSString)
    context.setObject(clearTimeout, forKeyedSubscript: "clearTimeout" as NSString)
    context.setObject(setInterval, forKeyedSubscript: "setInterval" as NSString)
    context.setObject(setTimeout, forKeyedSubscript: "setTimeout" as NSString)
    context.setObject(require, forKeyedSubscript: "__require__" as NSString)
    context.evaluateScript(requirePolyfill)
  }
}

fileprivate let requirePolyfill = """
require = (() => {
  const cache = {};
  return function (file) {
    if (cache[file]) {
      return cache[file];
    }
    const result = __require__(file);
    if (result) {
      cache[result.path] = result.module;
      return result.module;
    }
    return undefined;
  };
})();
"""
