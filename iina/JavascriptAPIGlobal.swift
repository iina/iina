//
//  JavascriptAPIGlobal.swift
//  iina
//
//  Created by Collider LI on 20/10/2020.
//  Copyright © 2020 lhc. All rights reserved.
//

import Foundation
import JavaScriptCore

@objc protocol JavascriptAPIGlobalControllerExportable: JSExport {
  func createPlayerInstance(_ options: [String: Any]) -> Any
  func postMessage(_ target: JSValue, _ name: String, _ data: JSValue)
  func onMessage(_ name: String, _ callback: JSValue)
}

@objc protocol JavascriptAPIGlobalChildExportable: JSExport {
  func getLabel() -> Any
  func postMessage(_ name: String, _ data: JSValue)
  func onMessage(_ name: String, _ callback: JSValue)
}

class JavascriptAPIGlobalController: JavascriptAPI, JavascriptAPIGlobalControllerExportable {
  var instances: [Int: PlayerCore] = [:]
  var childAPIs: [Int: JavascriptAPIGlobalChild] = [:]
  lazy var messageHub = JavascriptMessageHub(reference: self)
  private var instanceCounter = 0

  static var playerCores = Set<PlayerCore>()

  static var nonIdle: [PlayerCore] {
    playerCores.compactMap { $0.info.state == .idle ? nil : $0 }
  }

  override func cleanUp(_ instance: JavascriptPluginInstance) {
    messageHub.clearListeners()
    instances.values.forEach {
      $0.mainWindow.close()
      $0.shutdown()
      Self.playerCores.remove($0)
    }
    instances.removeAll()
    childAPIs.removeAll()
  }

  func createPlayerInstance(_ options: [String: Any]) -> Any {
    let url: String?
    if let urlString = options["url"] as? String {
      guard let allowedURL = shouldOpenURL(urlString) else {
        log("Player not created, URL needs permission: \(urlString)", level: .error)
        return false
      }
      url = allowedURL
    } else {
      url = nil
    }

    instanceCounter += 1
    // create the `PlayerCore` manually since it's managed directly by the plugin
    let pc = PlayerCore()
    Self.playerCores.insert(pc)
    pc.label = "\(instanceCounter)-\(pluginInstance.plugin.identifier)"
    pc.isManagedByPlugin = true
    pc.startMPV()
    if options["disableWindowAnimation"] as? Bool == true {
      pc.disableWindowAnimation = true
    }
    if options["disableUI"] as? Bool == true {
      pc.disableUI = true
    }
    if let label = options["label"] as? String {
      pc.userLabel = label
    }
    if options["enablePlugins"] as? Bool == true {
      pc.loadPlugins()
    } else {
      // load the current plugin only.
      // `reloadPlugin` will create a plugin instance if it's not loaded.
      pc.reloadPlugin(pluginInstance.plugin)
    }

    // associate child plugin
    let childPluginInstance = pc.plugins.first { $0.plugin == pluginInstance.plugin }!
    let childAPI = childPluginInstance.apis["global"] as! JavascriptAPIGlobalChild
    childAPI.parentAPI = self
    instances[instanceCounter] = pc
    childAPIs[instanceCounter] = childAPI

    // open file
    if let url {
      pc.openURLString(url)
    }

    return instanceCounter
  }

  func postMessage(_ target: JSValue, _ name: String, _ data: JSValue) {
    var receivers: [JavascriptAPIGlobalChild] = []
    if target.isNull {
      receivers = Array(childAPIs.values)
    } else if target.isNumber {
      let id = target.toNumber()!.intValue
      if let childAPI = childAPIs[id] {
        receivers = [childAPI]
      }
    } else if target.isString {
      let label = target.toString()
      if let pc = PlayerCore.playerCores.first(where: { $0.label == label }) {
        let childPluginInstance = pc.plugins.first { $0.plugin == pluginInstance.plugin }!
        receivers = [childPluginInstance.apis["global"] as! JavascriptAPIGlobalChild]
      }
    }
    guard !receivers.isEmpty else { return }
    let object = data.toObject()
    // Calling into another JSContext while this one is executing corrupts the JavaScriptCore heap.
    DispatchQueue.main.async {
      receivers.forEach {
        $0.messageHub.callListener(forEvent: name, withDataObject: object)
      }
    }
  }

  func onMessage(_ name: String, _ callback: JSValue) {
    messageHub.addListener(forEvent: name, callback: callback)
  }
}


class JavascriptAPIGlobalChild: JavascriptAPI, JavascriptAPIGlobalChildExportable {
  var parentAPI: JavascriptAPIGlobalController!
  lazy var messageHub = JavascriptMessageHub(reference: self)

  func getLabel() -> Any {
    return player?.userLabel ?? NSNull()
  }

  func postMessage(_ name: String, _ data: JSValue) {
    guard let parentAPI else { return }
    let object = data.toObject()
    let label = player?.label
    DispatchQueue.main.async { [weak parentAPI] in
      parentAPI?.messageHub.callListener(forEvent: name, withDataObject: object, userInfo: label)
    }
  }

  func onMessage(_ name: String, _ callback: JSValue) {
    messageHub.addListener(forEvent: name, callback: callback)
  }
}
