//
//  AppleScriptSupport.swift
//  iina
//
//  Created by Ryan Whitney on 2026-12-20.
//  Copyright © 2026 lhc. All rights reserved.
//

import Cocoa

// IINA.sdef refers to the properties, methods and classes in this file by name. Renaming one without updating
// the sdef breaks scripting at runtime, with no compiler error.
// Cocoa scripting calls them on the main thread.

// MARK: - Application

extension AppDelegate {

  func application(_ sender: NSApplication, delegateHandlesKey key: String) -> Bool {
    key == "scriptingPlayers"
  }

  @objc var scriptingPlayers: [PlayerCore] {
    PlayerCore.scriptingPlayers
  }
}

// MARK: - Player

extension PlayerCore {

  /// The players with media open, ordered front to back. Players that plugins create are not included.
  static var scriptingPlayers: [PlayerCore] {
    let windows = NSApp.orderedWindows
    func order(of player: PlayerCore) -> Int {
      player.currentWindow.flatMap(windows.firstIndex(of:)) ?? windows.count
    }
    return playerCores.filter { $0.info.state.active }.sorted { order(of: $0) < order(of: $1) }
  }

  override var objectSpecifier: NSScriptObjectSpecifier? {
    guard let application = NSScriptClassDescription(for: NSApplication.self) else { return nil }
    return NSUniqueIDSpecifier(containerClassDescription: application, containerSpecifier: nil,
                               key: "scriptingPlayers", uniqueID: scriptingID)
  }

  @objc var scriptingID: Int {
    playerNumber
  }

  @objc var scriptingName: String {
    getMediaTitle()
  }

  @objc var scriptingArtist: String {
    getMusicMetadata().artist
  }

  @objc var scriptingAlbum: String {
    getMusicMetadata().album
  }

  @objc var scriptingFile: URL? {
    guard let url = info.currentURL, url.isFileURL else { return nil }
    return url
  }

  @objc var scriptingURL: String {
    info.currentURL?.absoluteString ?? ""
  }

  @objc var scriptingIsPlaying: Bool {
    info.state == .playing
  }

  @objc var scriptingIsLoading: Bool {
    !info.state.loaded
  }

  @objc var scriptingCurrentTime: Double {
    get {
      syncPositionIfNeeded()
      return info.videoPosition?.second ?? 0
    }
    set {
      // mpv cannot seek before the file has loaded.
      guard requireFinite(newValue), info.state.loaded else { return }
      seek(absoluteSecond: max(0, newValue))
    }
  }

  @objc var scriptingDuration: Double {
    // Syncing the position also updates the duration, which changes as a stream plays.
    syncPositionIfNeeded()
    return info.videoDuration?.second ?? 0
  }

  // Getters that call `mpv` do so because `info` is updated asynchronously. A script that sets a value and reads
  // it back at once would get the old value from `info`.
  @objc var scriptingSpeed: Double {
    get { mpv.getDouble(MPVOption.PlaybackControl.speed) }
    set {
      // mpv does not accept a speed above 100.
      guard (AppData.mpvMinPlaybackSpeed...100).contains(newValue) else {
        return failScriptCommand("The speed must be from \(AppData.mpvMinPlaybackSpeed) to 100.")
      }
      setSpeed(newValue)
    }
  }

  @objc var scriptingVolume: Double {
    get { info.volume }
    set {
      guard requireFinite(newValue) else { return }
      setVolume(newValue)
    }
  }

  @objc var scriptingIsMuted: Bool {
    get { mpv.getFlag(MPVOption.Audio.mute) }
    set { toggleMute(newValue) }
  }

  @objc var scriptingLoopMode: FourCharCode {
    get {
      switch getLoopMode() {
      case .off: return ScriptingLoopMode.off
      case .file: return ScriptingLoopMode.file
      case .playlist: return ScriptingLoopMode.playlist
      }
    }
    set {
      switch newValue {
      case ScriptingLoopMode.off: setLoopMode(.off)
      case ScriptingLoopMode.file: setLoopMode(.file)
      case ScriptingLoopMode.playlist: setLoopMode(.playlist)
      default: break
      }
    }
  }

  @objc var scriptingIsShuffled: Bool {
    get { info.isShuffled }
    set {
      guard newValue != info.isShuffled else { return }
      toggleShuffle()
    }
  }

  @objc var scriptingAudioDelay: Double {
    get { mpv.getDouble(MPVOption.Audio.audioDelay) }
    set {
      guard requireFinite(newValue) else { return }
      setAudioDelay(newValue)
    }
  }

  @objc var scriptingSubtitleDelay: Double {
    get { mpv.getDouble(MPVOption.Subtitles.subDelay) }
    set {
      guard requireFinite(newValue) else { return }
      setSubDelay(newValue)
    }
  }

  @objc var scriptingIsSubtitleVisible: Bool {
    get { mpv.getFlag(MPVOption.Subtitles.subVisibility) }
    set { toggleSubVisibility(newValue) }
  }

  @objc var scriptingVideoWidth: Int {
    info.videoWidth ?? 0
  }

  @objc var scriptingVideoHeight: Int {
    info.videoHeight ?? 0
  }

  @objc var scriptingAspectRatio: String {
    get { info.unsureAspect }
    set {
      // `setVideoAspect` resets the aspect ratio to the default when given any other text.
      let isDefault = newValue.caseInsensitiveCompare("Default") == .orderedSame
      let isRatio = Aspect(string: newValue).map { $0.width > 0 && $0.height > 0 } ?? false
      guard isDefault || isRatio else {
        return failScriptCommand("The aspect ratio must be two positive numbers separated by a colon, or \"Default\".")
      }
      setVideoAspect(newValue)
    }
  }

  @objc var scriptingRotation: Int {
    get { mpv.getInt(MPVOption.Video.videoRotate) }
    set {
      guard AppData.rotations.contains(newValue) else {
        return failScriptCommand("The rotation must be 0, 90, 180 or 270.")
      }
      setVideoRotate(newValue)
    }
  }

  @objc var scriptingIsDeinterlaced: Bool {
    get { mpv.getFlag(MPVOption.Video.deinterlace) }
    set { toggleDeinterlace(newValue) }
  }

  @objc var scriptingIsFullScreen: Bool {
    get { mainWindow.fsState.isFullscreen }
    set {
      guard newValue != mainWindow.fsState.isFullscreen else { return }
      mainWindow.toggleWindowFullScreen()
    }
  }

  @objc var scriptingIsInMusicMode: Bool {
    get { isInMiniPlayer }
    set {
      if newValue {
        // IINA does not support Picture in Picture in music mode.
        guard mainWindow.pipStatus == .notInPIP else { return }
        switchToMiniPlayer()
      } else {
        switchBackFromMiniPlayer()
      }
    }
  }

  @objc var scriptingIsInPictureInPicture: Bool {
    get { mainWindow.pipStatus == .inPIP }
    set {
      if newValue {
        guard mainWindow.loaded, !isInMiniPlayer, mainWindow.pipStatus == .notInPIP else { return }
        mainWindow.enterPIP()
      } else {
        mainWindow.exitPIP()
      }
    }
  }

  @objc var scriptingIsFloatingOnTop: Bool {
    get { currentController.isOntop }
    set { currentController.setWindowFloatingOnTop(newValue) }
  }

  @objc var scriptingWindow: NSWindow? {
    currentWindow
  }
}

/// Makes the command that Cocoa scripting is executing fail, so that the script gets an error with this message.
private func failScriptCommand(_ message: String, number: Int = errOSACantAssign) {
  let command = NSScriptCommand.current()
  command?.scriptErrorNumber = number
  command?.scriptErrorString = message
}

/// Returns whether `value` is finite, and fails the command if it is not. JavaScript can send NaN and infinity.
private func requireFinite(_ value: Double, number: Int = errOSACantAssign) -> Bool {
  if !value.isFinite {
    failScriptCommand("The number must be finite.", number: number)
  }
  return value.isFinite
}

/// The four-character codes of the `loop mode` values in IINA.sdef.
private enum ScriptingLoopMode {
  static let off: FourCharCode = "LpNo".utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
  static let file: FourCharCode = "LpFl".utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
  static let playlist: FourCharCode = "LpPl".utf8.reduce(0) { $0 << 8 | FourCharCode($1) }
}

// MARK: - Commands

extension PlayerCore {

  @objc func handlePlayScriptCommand(_ command: NSScriptCommand) {
    guard info.state.loaded else { return }
    resume()
  }

  @objc func handlePauseScriptCommand(_ command: NSScriptCommand) {
    guard info.state.loaded else { return }
    pause()
  }

  @objc func handlePlayPauseScriptCommand(_ command: NSScriptCommand) {
    guard info.state.loaded else { return }
    togglePause()
  }

  @objc func handleStopScriptCommand(_ command: NSScriptCommand) {
    stopAndCloseWindow()
  }

  @objc func handleCloseScriptCommand(_ command: NSScriptCommand) {
    stopAndCloseWindow()
  }

  /// Stops playback and closes the window of the player.
  ///
  /// `stop()` alone leaves the window open if it is minimized, or hidden for Picture in Picture.
  private func stopAndCloseWindow() {
    guard mainWindow.pipStatus == .notInPIP else {
      // IINA shows the window again when Picture in Picture ends, so close the window after that.
      var observer: NSObjectProtocol?
      observer = NotificationCenter.default.addObserver(forName: .iinaPIPStatusChanged, object: mainWindow,
                                                        queue: .main) { [unowned self] _ in
        observer.map(NotificationCenter.default.removeObserver)
        stopAndCloseWindow()
      }
      mainWindow.exitPIP()
      return
    }
    // Closing the window stops playback. A player that is still loading may have no window to close.
    currentController.close()
    if info.state.active {
      stop()
    }
  }

  @objc func handleSeekScriptCommand(_ command: NSScriptCommand) {
    guard let seconds = command.evaluatedArguments?["seconds"] as? Double,
          requireFinite(seconds, number: errAECoercionFail), info.state.loaded else { return }
    seek(relativeSecond: seconds, option: .exact)
  }

  @objc func handleNextFrameScriptCommand(_ command: NSScriptCommand) {
    guard info.state.loaded else { return }
    pause()
    frameStep(backwards: false)
  }

  @objc func handlePreviousFrameScriptCommand(_ command: NSScriptCommand) {
    guard info.state.loaded else { return }
    pause()
    frameStep(backwards: true)
  }

  @objc func handleNextMediaScriptCommand(_ command: NSScriptCommand) {
    guard info.state.loaded else { return }
    navigateInPlaylist(nextMedia: true)
  }

  @objc func handlePreviousMediaScriptCommand(_ command: NSScriptCommand) {
    guard info.state.loaded else { return }
    navigateInPlaylist(nextMedia: false)
  }

  @objc func handleTakeScreenshotScriptCommand(_ command: NSScriptCommand) {
    guard info.state.loaded else { return }
    screenshot()
  }
}

/// A command that controls a player.
///
/// When a script names a player, Cocoa scripting calls that player's handler directly. Otherwise it calls
/// `performDefaultImplementation`, which passes the command to the frontmost player.
class PlayerScriptCommand: NSScriptCommand {

  override func performDefaultImplementation() -> Any? {
    guard let player = PlayerCore.scriptingPlayers.first,
          let playerDescription = player.classDescription as? NSScriptClassDescription,
          let handler = playerDescription.selector(forCommand: commandDescription) else { return nil }
    player.perform(handler, with: self)
    return nil
  }
}

/// Passes URL events to the handler in `AppDelegate`.
///
/// The sdef declares `open URL`, so once Cocoa scripting loads the sdef, it receives URL events in place of
/// that handler.
class OpenURLScriptCommand: NSScriptCommand {

  override func performDefaultImplementation() -> Any? {
    guard let appleEvent else { return nil }
    AppDelegate.shared.handleURLEvent(event: appleEvent, withReplyEvent: NSAppleEventDescriptor.null())
    return nil
  }
}
