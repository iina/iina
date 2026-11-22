//
//  JavascriptPlugin.swift
//  iina
//
//  Created by Collider LI on 11/9/2018.
//  Copyright © 2018 lhc. All rights reserved.
//

import Foundation
import JavaScriptCore
import Just
import CryptoKit

fileprivate let githubRepoRegex = Regex("^[\\w-]+/[\\w-]+$")
fileprivate let idRegex = Regex("^([\\w-_]+\\.)+[\\w-_]+$")

class JavascriptPlugin: NSObject {
  enum Permission: String {
    case networkRequest = "network-request"
    case showOSD = "show-osd"
    case showAlert = "show-alert"
    case displayVideoOverlay = "video-overlay"
    case accessFileSystem = "file-system"
    /// Run external programs via `iina.utils.exec`. Kept separate from `accessFileSystem`
    /// so that granting a plugin file access does not implicitly grant arbitrary code
    /// execution (least privilege).
    case executeProcess = "execute"

    var isDangerous: Bool {
      switch self {
      case .networkRequest, .accessFileSystem, .executeProcess:
        return true
      default:
        return false
      }
    }
  }

  enum PluginError: Error {
    case fileNotFound(String)
    case cannotUnpackage(String, String)
    case invalidURL(String)
    case cannotDownload(String, String)
    case cannotLoadPlugin
  }

  static var hasYTDL: Bool {
    return plugins.contains { $0.enabled && $0.identifier == "io.iina.ytdl" }
  }

  static var plugins = loadPlugins() {
    didSet {
      NotificationCenter.default.post(Notification(name: .iinaPluginChanged))
    }
  }

  var globalInstance: JavascriptPluginInstance?

  @objc var enabled: Bool {
    didSet {
      UserDefaults.standard.set(enabled, forKey: "PluginEnabled." + identifier)
      if enabled {
        registerSubProviders()
      } else {
        removeSubProviders()
      }
      reloadGlobalInstance()
      PlayerCore.reloadPluginForAll(self)
      NotificationCenter.default.post(Notification(name: .iinaPluginChanged))
    }
  }

  let name: String
  let authorName: String
  let authorEmail: String?
  let authorURL: String?
  var identifier: String
  let version: String
  let desc: String?
  /// The plugin is a symlink of an external folder, mainly by the CLI
  var isExternal: Bool = false

  /// Set once the trust-on-first-use integrity check has run for this plugin object, so it is
  /// done at most once regardless of how many instances (per-player + global) are created.
  private var integrityVerified = false

  var root: URL
  let entryPath: String
  let globalEntryPath: String?
  let preferencesPage: String?
  let helpPage: String?

  let githubRepo: String?
  let githubVersion: Int?

  let permissions: Set<Permission>
  let domainList: [String]

  var subProviders: [[String: String]]?
  let sidebarTabName: String?

  var entryURL: URL
  var globalEntryURL: URL?
  var preferencesPageURL: URL?
  var helpPageURL: URL?
  var githubURLString: String? {
    guard let githubRepo else { return nil }
    return "https://github.com/\(githubRepo)"
  }

  var supportAutoUpdate: Bool { githubRepo == nil || githubVersion == nil }

  lazy var preferences: [String: Any] = {
    NSDictionary(contentsOfFile: preferencesFileURL.path) as? [String: Any] ?? [:]
  }()
  let defaultPreferences: [String: Any]

  static func recreateAllPlugins() {
    plugins = loadPlugins()
  }

  static private func loadPlugins() -> [JavascriptPlugin] {
    guard IINA_ENABLE_PLUGIN_SYSTEM else { return [] }

    guard let contents = try?
      FileManager.default.contentsOfDirectory(at: Utility.pluginsURL,
                                              includingPropertiesForKeys: [.isDirectoryKey],
                                              options: [.skipsHiddenFiles, .skipsPackageDescendants])
    else {
      Logger.log("Unable to read plugin directory.")
      return []
    }

    let orderArray = UserDefaults.standard.array(forKey: "PluginOrder") as? [String] ?? []
    let order = Array(NSOrderedSet(array: orderArray)) as! [String]
    let orderDict = [String: Int](uniqueKeysWithValues: zip(order, 0...order.count))
    var identifiers = Set<String>()

    let result = contents
      .filter {
        ($0.pathExtension == "iinaplugin" && $0.isExistingDirectory) ||
          ($0.pathExtension == "iinaplugin-dev")
      }
      .compactMap { path_ -> JavascriptPlugin? in
        let isDev = path_.pathExtension == "iinaplugin-dev"
        let path = isDev ? path_.resolvingSymlinksInPath() : path_
        if let plugin = JavascriptPlugin(filename: path.lastPathComponent, externalURL: isDev ? path : nil) {
          if identifiers.contains(plugin.identifier) {
            Utility.showAlert("duplicated_plugin_id", comment: nil, arguments: [plugin.identifier])
            plugin.identifier += ".\(UUID().uuidString)"
          }
          identifiers.insert(plugin.identifier)
          return plugin
        }
        return nil
      }
      .sorted { orderDict[$0.identifier, default: Int.max] < orderDict[$1.identifier, default: Int.max] }

    savePluginOrder(result)
    return result
  }

  static func loadGlobalInstances() {
    plugins.forEach { plugin in
      guard plugin.enabled else { return }
      if plugin.globalEntryPath != nil {
        plugin.globalInstance = .init(player: nil, plugin: plugin)
      }
    }
  }

  func reloadGlobalInstance(forced: Bool = false) {
    guard globalEntryPath != nil else { return }

    if globalInstance == nil {
      guard enabled else { return }
      globalInstance = .init(player: nil, plugin: self)
    } else {
      if enabled {
        // no need to reload, unless forced
        guard forced else { return }
        globalInstance = .init(player: nil, plugin: self)
      } else {
        globalInstance = nil
      }
    }
  }

  static func savePluginOrder(_ values: [JavascriptPlugin]? = nil) {
    UserDefaults.standard.set((values ?? plugins).map({ $0.identifier }), forKey: "PluginOrder")
  }

  /// Move the entries of `sourceDir` into `destDir` without invoking a shell.
  ///
  /// When `descendingIntoSingleDirectory` is true (GitHub source archives wrap every
  /// file in a single `<repo>-<branch>/` folder), the contents of that one wrapper
  /// directory are moved instead of the wrapper itself.
  private static func moveContents(of sourceDir: URL, into destDir: URL,
                                   descendingIntoSingleDirectory: Bool) throws {
    let fm = FileManager.default
    var source = sourceDir
    if descendingIntoSingleDirectory {
      let entries = try fm.contentsOfDirectory(at: sourceDir, includingPropertiesForKeys: [.isDirectoryKey])
      let dirs = entries.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
      guard dirs.count == 1, let wrapper = dirs.first else {
        throw PluginError.cannotUnpackage("", "Unexpected archive layout: expected a single top-level directory")
      }
      source = wrapper
    }
    for item in try fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
      try fm.moveItem(at: item, to: destDir.appendingPathComponent(item.lastPathComponent))
    }
  }

  @discardableResult
  static func create(fromPackageURL url: URL) throws -> JavascriptPlugin {
    guard FileManager.default.fileExists(atPath: url.path) else {
      throw PluginError.fileNotFound(url.path)
    }

    Logger.log("Installing plugin from file: \(url.path)", level: .debug)

    let fm = FileManager.default
    let pluginsRoot = Utility.pluginsURL
    let tempFolder = ".temp.\(UUID().uuidString)"
    let tempFolderURL = pluginsRoot.appendingPathComponent(tempFolder)
    let tempDecompressURL = pluginsRoot.appendingPathComponent("\(tempFolder)-1")

    defer {
      try? fm.removeItem(at: tempDecompressURL)
    }

    func removeTempPluginFolder() {
      try? fm.removeItem(at: tempFolderURL)
    }

    do {
      try fm.createDirectory(at: tempFolderURL, withIntermediateDirectories: true)
      try fm.createDirectory(at: tempDecompressURL, withIntermediateDirectories: true)
    } catch {
      removeTempPluginFolder()
      throw PluginError.cannotUnpackage("", "Cannot create temporary directories: \(error.localizedDescription)")
    }

    // Unpack without a shell: the package path is a literal argv argument to `unzip`,
    // so a filename containing shell metacharacters (quotes, `$(...)`, `;`, …) is treated
    // as data, never interpreted. This closes the command-injection vector that existed
    // when the path was interpolated into a `/bin/sh -c` string.
    let (process, stdout, stderr) = Process.run(
      ["/usr/bin/unzip", "-q", "-o", url.path, "-d", tempDecompressURL.path])

    guard process.terminationStatus == 0 else {
      let outText = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "None"
      let errText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "None"
      removeTempPluginFolder()
      throw PluginError.cannotUnpackage(outText, errText)
    }

    do {
      try moveContents(of: tempDecompressURL, into: tempFolderURL, descendingIntoSingleDirectory: false)
    } catch {
      removeTempPluginFolder()
      throw PluginError.cannotUnpackage("", "Cannot move plugin files: \(error.localizedDescription)")
    }

    guard let plugin = JavascriptPlugin(filename: tempFolder) else {
      removeTempPluginFolder()
      throw PluginError.cannotLoadPlugin
    }
    return plugin
  }

  @discardableResult
  static func standardizeGithubURL(_ urlString: String) throws -> URL {
    var formatted: String
    if githubRepoRegex.matches(urlString) {
      formatted = "https://github.com/\(urlString)"
    } else {
      guard Regex("^https://github.com/[\\w-]+/[\\w-]+/?$").matches(urlString) else {
        throw PluginError.invalidURL(urlString)
      }
      formatted = urlString
    }

    guard let url = NSURL(string: formatted)?.standardized else {
      throw PluginError.invalidURL(formatted)
    }
    return url
  }

  @discardableResult
  static func create(fromGitURL urlString: String) throws -> JavascriptPlugin {
    let url = try standardizeGithubURL(urlString)

    Logger.log("Installing plugin from GitHub URL: \(url)", level: .debug)

    let fm = FileManager.default
    let pluginsRoot = Utility.pluginsURL
    let tempFolder = ".temp.\(UUID().uuidString)"
    let tempFolderURL = pluginsRoot.appendingPathComponent(tempFolder)
    let tempZipURL = pluginsRoot.appendingPathComponent("\(tempFolder).zip")
    let tempDecompressURL = pluginsRoot.appendingPathComponent("\(tempFolder)-1")
    let githubMasterURL = url.appendingPathComponent("archive/main.zip").absoluteString

    defer {
      try? fm.removeItem(at: tempZipURL)
      try? fm.removeItem(at: tempDecompressURL)
    }
    
    // If there is a iinaplgz file inside the latest release, use the plgz file
    
    let response = Just.get("https://api.github.com/repos\(url.path)/releases/latest")

    if response.ok,
       let json = response.json as? [String: Any],
       let assets = json["assets"] as? [[String: Any]],
       let plgzItem = assets.first(where: { ($0["name"] as? String)?.hasSuffix(".iinaplgz") ?? false }),
       let dlURL = plgzItem["browser_download_url"] as? String
    {
      do {
        let plgzName = plgzItem["name"] as! String
        let destURL = Utility.tempDirURL.appendingPathComponent(plgzName)
        let downloadResponse = Just.get(dlURL)
        try downloadResponse.content?.write(to: destURL)
        return try create(fromPackageURL: destURL)
      } catch {
        Logger.log("Cannot find an iinaplgz file in the latest release", level: .debug)
      }
    }
    
    // Otherwise, install from source
    Logger.log("Installing from source", level: .debug)

    func removeTempPluginFolder() {
      try? fm.removeItem(at: tempFolderURL)
    }

    // Download and unpack without a shell. `Just.get` fetches the archive (no `curl`
    // subprocess, no `>` redirect) and the paths are passed to `unzip` as literal argv
    // arguments, so neither the URL nor the temp paths can be interpreted by a shell.
    let downloadResponse = Just.get(githubMasterURL)
    guard downloadResponse.ok, let content = downloadResponse.content else {
      throw PluginError.cannotDownload("None", "Failed to download \(githubMasterURL)")
    }
    do {
      try fm.createDirectory(at: tempFolderURL, withIntermediateDirectories: true)
      try fm.createDirectory(at: tempDecompressURL, withIntermediateDirectories: true)
      try content.write(to: tempZipURL)
    } catch {
      removeTempPluginFolder()
      throw PluginError.cannotDownload("None", "Cannot prepare download: \(error.localizedDescription)")
    }

    let (process, stdout, stderr) = Process.run(
      ["/usr/bin/unzip", "-q", "-o", tempZipURL.path, "-d", tempDecompressURL.path])

    guard process.terminationStatus == 0 else {
      let outText = String(data: stdout.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "None"
      let errText = String(data: stderr.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? "None"
      removeTempPluginFolder()
      throw PluginError.cannotDownload(outText, errText)
    }

    do {
      try moveContents(of: tempDecompressURL, into: tempFolderURL, descendingIntoSingleDirectory: true)
    } catch {
      removeTempPluginFolder()
      throw PluginError.cannotDownload("None", "Cannot move plugin files: \(error.localizedDescription)")
    }

    guard let plugin = JavascriptPlugin(filename: tempFolder) else {
      removeTempPluginFolder()
      throw PluginError.cannotLoadPlugin
    }

    if plugin.githubVersion == nil || plugin.githubURLString == nil {
      Logger.log("The plugin \(plugin.name) doesn't contain a ghVersion field or its ghRepo doesn't match the current requested URL \(url.absoluteString).", level: .warning)
    }
    return plugin
  }

  init?(filename: String, externalURL: URL? = nil) {
    // find package
    let url = externalURL ?? Utility.pluginsURL.appendingPathComponent(filename)
    Logger.log("Loading JS plugin from \(url.path)")
    guard url.isFileURL && url.isExistingDirectory else {
      Logger.log("The plugin package doesn't exist.")
      return nil
    }

    // read package
    guard
      let data = try? Data(contentsOf: url.appendingPathComponent("Info.json"), options: .mappedIfSafe),
      let jsonResult = try? JSONSerialization.jsonObject(with: data, options: .mutableLeaves),
      let jsonDict = jsonResult as? [String: Any]
      else {
      Logger.log("Cannot read plugin package content.", level: .error)
      return nil
    }

    // read json
    guard
      let name = jsonDict["name"] as? String,
      let author = jsonDict["author"] as? [String: String],
      let authorName = author["name"],
      let identifier = jsonDict["identifier"] as? String,
      let version = jsonDict["version"] as? String,
      let entry = jsonDict["entry"] as? String
      else {
      Logger.log("Info.json must contain these keys: name, author, identifier, version and entry.", level: .error)
      return nil
    }

    guard idRegex.matches(identifier) else {
      Logger.log("Plugin ID \"\(identifier)\"should comply with the Reverse domain name notation", level: .error)
      return nil
    }

    self.root = url

    // e.g. "localized": { "fr": { "name": ..., "description": ..., "sidebarTab": { "name": ... } } }
    let l10nDict = jsonDict["localized"] as? [String: [String: Any]] ?? [:]
    // Also search for "en" (we assume Info.json is in English; won't cause big problem if it's not).
    let preferredLang = Bundle.preferredLocalizations(from: ["en"] + Array(l10nDict.keys)).first
    let preferredL10n: [String: Any]? = preferredLang.flatMap { l10nDict[$0] }

    func l10n(_ key: String, fallback: String?) -> String? {
      if let preferredL10n, let value = preferredL10n[key] as? String {
        return value
      }
      return fallback
    }

    func l10nNested(_ key: String, _ subKey: String, fallback: String?) -> String? {
      if let preferredL10n, let value = (preferredL10n[key] as? [String: Any])?[subKey] as? String {
        return value
      }
      return fallback
    }

    self.name = l10n("name", fallback: name) ?? name
    self.version = version
    self.entryPath = entry
    self.globalEntryPath = jsonDict["globalEntry"] as? String
    self.authorName = authorName
    self.authorURL = author["url"]
    self.authorEmail = author["email"]
    self.identifier = identifier
    self.desc = l10n("description", fallback: jsonDict["description"] as? String)
    self.preferencesPage = jsonDict["preferencesPage"] as? String
    self.helpPage = jsonDict["helpPage"] as? String
    self.domainList = (jsonDict["allowedDomains"] as? [String]) ?? []
    self.subProviders = jsonDict["subtitleProviders"] as? [[String: String]]

    if externalURL != nil {
      self.isExternal = true
    }

    if let sidebarTabDef = jsonDict["sidebarTab"] as? [String: String] {
      self.sidebarTabName = l10nNested("sidebarTab", "name", fallback: sidebarTabDef["name"])
    } else {
      self.sidebarTabName = nil
    }

    self.enabled = UserDefaults.standard.bool(forKey: "PluginEnabled." + identifier)

    if let ghRepo = jsonDict["ghRepo"] as? String {
      if githubRepoRegex.matches(ghRepo) {
        self.githubRepo = ghRepo
      } else {
        Logger.log("Invalid ghRepo format", level: .error)
        return nil
      }
    } else {
      self.githubRepo = nil
    }
    self.githubVersion = jsonDict["ghVersion"] as? Int

    var permissions = Set<Permission>()
    if let permList = jsonDict["permissions"] as? [String] {
      permList.forEach {
        if let p = Permission(rawValue: $0) {
          permissions.insert(p)
        } else {
          Logger.log("Unknown permission: \($0)", level: .warning)
        }
      }
    }
    self.permissions = permissions

    guard let entryURL = resolvePath(entryPath, root: root) else {
      Logger.log("The entry file \(entryPath) doesn't exist", level: .error)
      return nil
    }
    self.entryURL = entryURL
    
    if let globalEntryPath {
      guard let globalEntryURL = resolvePath(globalEntryPath, root: root) else {
        Logger.log("The entry file \(globalEntryPath) doesn't exist", level: .error)
        return nil
      }
      self.globalEntryURL = globalEntryURL
    }
    
    self.preferencesPageURL = resolvePath(preferencesPage, root: root)
    self.helpPageURL = resolvePath(helpPage, root: root, allowNetwork: true)

    if let defaultPreferences = jsonDict["preferenceDefaults"] as? [String: Any] {
      self.defaultPreferences = defaultPreferences
    } else {
      Logger.log("Unable to read preferenceDefaults", level: .warning)
      self.defaultPreferences = [:]
    }

    super.init()

    if (enabled) {
      registerSubProviders()
    }
    Logger.log("Loaded JS plugin: \(name) \(version)\(enabled ? "" : " (disabled)")")
  }

  func registerSubProviders() {
    guard let subProviders else { return }
    for provider in subProviders {
      guard let spID = provider["id"], let spName = provider["name"] else {
        Logger.log("A subtitle provider declaration should have an id and a name.", level: .error)
        continue
      }
      OnlineSubtitle.Providers.registerFromPlugin(identifier, name, id: spID, name: spName)
    }
  }

  func removeSubProviders() {
    OnlineSubtitle.Providers.removeAllFromPlugin(identifier)
  }

  func normalizePath() {
    let pluginsURL = Utility.pluginsURL
    let fileManager = FileManager.default

    var dest = pluginsURL.appendingPathComponent("\(identifier).iinaplugin")
    if fileManager.fileExists(atPath: dest.path) {
      for i in 2..<Int.max {
        dest = pluginsURL.appendingPathComponent("\(identifier)-\(i).iinaplugin")
        if !fileManager.fileExists(atPath: dest.path) { break }
      }
    }

    do {
      try fileManager.moveItem(at: self.root, to: dest)
      self.root = dest
      self.entryURL = resolvePath(entryPath, root: root)!
      if let globalEntryPath {
        self.globalEntryURL = resolvePath(globalEntryPath, root: root)!
      }
      self.preferencesPageURL = resolvePath(preferencesPage, root: root)
      self.helpPageURL = resolvePath(helpPage, root: root, allowNetwork: true)
      // Authoritatively (re)pin the integrity hash now that the plugin is at its final root.
      // This covers first install and update (update produces a new plugin that is normalized
      // here), so a subsequent load sees a matching pin rather than a false tamper warning.
      PluginIntegrity.pin(identifier: identifier, root: root, githubRepo: githubRepo, version: version)
      integrityVerified = true
    } catch let error {
      Utility.showAlert(error.localizedDescription)
    }
  }

  /// Trust-on-first-use integrity check (grill F12: plugins install/update from GitHub with no
  /// signature or checksum). The first time a plugin is seen its content hash is pinned; if the
  /// on-disk files later differ from the pin without going through install/update, this logs a
  /// security warning. Idempotent per plugin object and intentionally non-fatal — it never blocks
  /// loading, so a hashing edge case cannot brick a user's plugins.
  func verifyIntegrity() {
    guard !integrityVerified else { return }
    integrityVerified = true
    PluginIntegrity.verify(identifier: identifier, root: root, githubRepo: githubRepo, version: version)
  }

  @discardableResult
  func remove() -> Int? {
    let pos = JavascriptPlugin.plugins.firstIndex(of: self)
    if let pos {
      JavascriptPlugin.plugins.remove(at: pos)
    }
    try? FileManager.default.removeItem(at: root)
    PluginIntegrity.clear(identifier: identifier)
    return pos
  }

  func checkNewVersion() async throws -> String? {
    try await withCheckedThrowingContinuation { continuation in
      guard let ghVersion = githubVersion, let ghRepo = githubRepo else {
        continuation.resume(returning: nil)
        return
      }
      Just.get("https://raw.githubusercontent.com/\(ghRepo)/main/Info.json", asyncCompletionHandler:  { result in
        if result.ok,
           let json = result.json as? [String: Any],
           let newGHVersion = json["ghVersion"] as? Int,
           let newVersion = json["version"] as? String {
          if newGHVersion > ghVersion {
            continuation.resume(returning: newVersion)
          } else {
            continuation.resume(returning: nil)
          }
        } else {
          continuation.resume(throwing: PluginError.cannotDownload(result.description, result.text ?? ""))
        }
      })
    }
  }

  func updated() throws -> JavascriptPlugin? {
    if let ghURL = githubURLString {
      let plugin = try JavascriptPlugin.create(fromGitURL: ghURL)
      guard plugin.identifier == identifier else {
        Logger.log("The updated plugin has an identifier \(plugin.identifier), which doesn't match the current one (\(identifier))", level: .error)
        throw PluginError.cannotLoadPlugin
      }
      return plugin
    }
    return nil
  }

  func syncPreferences() {
    let url = preferencesFileURL
    Utility.createFileIfNotExist(url: url)
    do {
      try (preferences as NSDictionary).write(to: url)
    } catch let e {
      Logger.log("Unable to write preferences file: \(e.localizedDescription)", level: .error)
    }
  }

  private var preferencesFileURL: URL {
    let url = Utility.pluginsURL
      .appendingPathComponent(".preferences", isDirectory: true)
    Utility.createDirIfNotExist(url: url)
    return url.appendingPathComponent("\(identifier).plist", isDirectory: false)
  }

  lazy var dataURL: URL = {
    let url = Utility.pluginsURL.appendingPathComponent(".data", isDirectory: true)
      .appendingPathComponent(identifier, isDirectory: true)
    Utility.createDirIfNotExist(url: url)
    return url
  }()

  lazy var tmpURL: URL = {
    let url = Utility.tempDirURL.appendingPathComponent("iina-\(identifier)", isDirectory: true)
    Utility.createDirIfNotExist(url: url)
    return url
  }()

  func localizedPermissions(_ permissions: Set<Permission>? = nil, newLine: String = "\n") -> [(name: String, desc: String, isDangerous: Bool)] {
    let permissions = permissions ?? self.permissions

    let sorted = permissions.sorted { (a, b) in
      let da = a.isDangerous, db = b.isDangerous
      if da == db { return a.rawValue < b.rawValue }
      return da
    }

    return sorted.map { permission in
      func localize(_ key: String) -> String {
        return NSLocalizedString("permissions.\(permission.rawValue).\(key)", comment: "")
      }
      var desc = localize("desc")
      if case .networkRequest = permission {
        if domainList.contains("*") {
          desc += "\(newLine)- \(localize("any_site"))"
        } else {
          desc += "\(newLine)- "
          desc += domainList.joined(separator: "\(newLine)- ")
        }
      }

      return (name: localize("name"), desc: desc, isDangerous: permission.isDangerous)
    }
  }
}


fileprivate func resolvePath(_ path: String?, root: URL, allowNetwork: Bool = false) -> URL? {
  guard let path else { return nil }
  if path.hasPrefix("http://") || path.hasPrefix("https://") {
    if allowNetwork { return URL(string: path) }
    else { return nil }
  } else {
    let url = root.appendingPathComponent(path).standardized
    if url.absoluteString.hasPrefix(root.absoluteString) {
      guard FileManager.default.fileExists(atPath: url.path) else {
        Logger.log("The file \(path) doesn't exist", level: .error)
        return nil
      }
      return url
    } else {
      Logger.log("The file path \(path) is invalid", level: .error)
      return nil
    }
  }
}


/// Trust-on-first-use (TOFU) integrity tracking for JavaScript plugins (grill F12).
///
/// Plugins install and auto-update from a GitHub repository with no signature or checksum, so a
/// tampered plugin directory — from a compromised update, or from another process modifying the
/// files after the user granted permissions — would run unnoticed. This records a deterministic
/// content hash (the "pin") when a plugin is installed, updated, or first seen, and detects when
/// the on-disk files no longer match what was pinned. Detection is non-fatal by design: it logs a
/// warning rather than blocking, so a hashing edge case can never render a user's plugins
/// unloadable. Enforcement (refusing to load a mismatched, dangerously-permissioned plugin) can be
/// layered on later once the hash is proven stable across the real plugin ecosystem.
enum PluginIntegrity {
  private static let defaultsKey = "PluginIntegrity"

  struct Record: Codable {
    var sha256: String
    var githubRepo: String?
    var version: String
    var pinnedAt: Date
  }

  /// Deterministic SHA-256 over every regular file under `root`: for each file, in sorted order of
  /// its path relative to `root`, the relative path bytes then the file bytes are hashed. Sorting
  /// and including the relative path make the digest stable across runs and independent of
  /// filesystem enumeration order.
  static func hash(ofDirectory root: URL) throws -> String {
    let fm = FileManager.default
    guard let enumerator = fm.enumerator(at: root,
                                         includingPropertiesForKeys: [.isRegularFileKey],
                                         options: [.skipsHiddenFiles]) else {
      throw CocoaError(.fileReadUnknown)
    }
    let base = root.standardizedFileURL.path
    var files: [(rel: String, url: URL)] = []
    for case let url as URL in enumerator {
      guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
      var rel = url.standardizedFileURL.path
      if rel.hasPrefix(base + "/") { rel.removeFirst(base.count + 1) }
      files.append((rel, url))
    }
    files.sort { $0.rel < $1.rel }
    var hasher = SHA256()
    for file in files {
      hasher.update(data: Data(file.rel.utf8))
      hasher.update(data: try Data(contentsOf: file.url))
    }
    return hasher.finalize().map { String(format: "%02x", $0) }.joined()
  }

  static func record(for identifier: String) -> Record? {
    guard let dict = UserDefaults.standard.dictionary(forKey: defaultsKey),
          let data = dict[identifier] as? Data,
          let record = try? JSONDecoder().decode(Record.self, from: data) else { return nil }
    return record
  }

  private static func store(_ record: Record?, for identifier: String) {
    var dict = UserDefaults.standard.dictionary(forKey: defaultsKey) ?? [:]
    if let record, let data = try? JSONEncoder().encode(record) {
      dict[identifier] = data
    } else {
      dict.removeValue(forKey: identifier)
    }
    UserDefaults.standard.set(dict, forKey: defaultsKey)
  }

  /// Authoritatively record the current content hash as trusted. Called on install and update,
  /// after the plugin is at its final location. Warns if it changes the pinned GitHub source for
  /// an identifier (a silent source switch is suspicious).
  static func pin(identifier: String, root: URL, githubRepo: String?, version: String) {
    guard let sha = try? hash(ofDirectory: root) else {
      Logger.log("Could not hash plugin \(identifier) to pin its integrity", level: .warning)
      return
    }
    if let previous = record(for: identifier), previous.githubRepo != githubRepo {
      Logger.log("Plugin \(identifier) changed its GitHub source from \(previous.githubRepo ?? "none") to \(githubRepo ?? "none")",
                 level: .warning)
    }
    store(Record(sha256: sha, githubRepo: githubRepo, version: version, pinnedAt: Date()), for: identifier)
  }

  /// Trust-on-first-use verification. With no prior pin, the current hash is pinned (first use is
  /// trusted). With a prior pin, a hash mismatch is reported as possible tampering. Never throws
  /// and never blocks the caller.
  static func verify(identifier: String, root: URL, githubRepo: String?, version: String) {
    guard let sha = try? hash(ofDirectory: root) else {
      Logger.log("Could not hash plugin \(identifier) to verify its integrity", level: .warning)
      return
    }
    guard let previous = record(for: identifier) else {
      // First time we have seen this plugin (e.g. installed before integrity tracking existed, or
      // a bundled plugin). Trust and pin it.
      store(Record(sha256: sha, githubRepo: githubRepo, version: version, pinnedAt: Date()), for: identifier)
      return
    }
    if previous.sha256 != sha {
      Logger.log("""
        Integrity check FAILED for plugin \(identifier): on-disk files do not match the pinned \
        hash recorded on \(previous.pinnedAt). The plugin may have been modified outside of IINA's \
        install/update. Re-install it from a trusted source if you did not expect this.
        """, level: .warning)
    }
  }

  static func clear(identifier: String) {
    store(nil, for: identifier)
  }
}
