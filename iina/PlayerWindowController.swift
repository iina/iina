//
//  PlayerWindowController.swift
//  iina
//
//  Created by Yuze Jiang on 2/15/20.
//  Copyright © 2020 lhc. All rights reserved.
//

import Cocoa

fileprivate extension NSImage.SymbolConfiguration {
  static let playIconConfig = {
    if #available(macOS 26.0, *) {
      NSImage.SymbolConfiguration(pointSize: 24, weight: .bold)
    } else {
      NSImage.SymbolConfiguration(pointSize: 24, weight: .regular)
    }
  }()
}
fileprivate let OSDAnimationDuration = 0.5

class PlayerWindowController: NSWindowController, NSWindowDelegate {

  unowned var player: PlayerCore

  var videoView: VideoView {
    fatalError("Subclass must implement")
  }

  // MARK: - OSD

  var osdView: OSDView!
  var hideOSDTimer: Timer?
  var osdAnimationState: UIAnimationState = .hidden
  var isShowingPersistentOSD = false
  var osdContext: Any?

  /// Animation state of the hide/show part.
  enum UIAnimationState {
    case shown, hidden, willShow, willHide
  }

  var menuActionHandler: MainMenuActionHandler!
  
  var isOntop = false {
    didSet {
      player.mpv.setFlag(MPVOption.Window.ontop, isOntop)
    }
  }
  var loaded = false
  
  let subsystem: Logger.Subsystem

  init(playerCore: PlayerCore) {
    self.player = playerCore
    subsystem = Logger.makeSubsystem("window\(player.playerNumber)", ["macwindow"])
    super.init(window: nil)
    window = makeWindow()
  }

  func makeWindow() -> NSWindow {
    fatalError("Subclasses must override makeWindow()")
  }

  func setUpWindowIfNeeded() {
    guard !loaded else { return }
    setUpWindow()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  // Cached user defaults values
  internal lazy var followGlobalSeekTypeWhenAdjustSlider: Bool = Preference.bool(for: .followGlobalSeekTypeWhenAdjustSlider)
  internal lazy var useExactSeek: Preference.SeekOption = Preference.enum(for: .useExactSeek)
  internal lazy var relativeSeekAmount: Int = Preference.integer(for: .relativeSeekAmount)
  internal lazy var volumeScrollAmount: Int = Preference.integer(for: .volumeScrollAmount)
  internal lazy var playbackSpeedScrollAmount: Int = Preference.integer(for: .playbackSpeedScrollAmount)
  internal lazy var singleClickAction: Preference.MouseClickAction = Preference.enum(for: .singleClickAction)
  internal lazy var doubleClickAction: Preference.MouseClickAction = Preference.enum(for: .doubleClickAction)
  internal lazy var horizontalScrollAction: Preference.ScrollAction = Preference.enum(for: .horizontalScrollAction)
  internal lazy var verticalScrollAction: Preference.ScrollAction = Preference.enum(for: .verticalScrollAction)
  
  internal var observedPrefKeys: [Preference.Key] = [
    .enableToneMapping,
    .enableToneMappingParamOverride,
    .enableToneMappingTargetPeakOverride,
    .toneMappingTargetPeak,
    .loadIccProfile,
    .toneMappingAlgorithm,
    .toneMappingParamOverride,
    .toneMappingTargetPeakOverride,
    .themeMaterial,
    .showRemainingTime,
    .alwaysFloatOnTop,
    .maxVolume,
    .useExactSeek,
    .relativeSeekAmount,
    .volumeScrollAmount,
    .playbackSpeedScrollAmount,
    .singleClickAction,
    .doubleClickAction,
    .horizontalScrollAction,
    .verticalScrollAction,
    .playlistShowMetadata,
    .playlistShowMetadataInMusicMode,
    .autoSwitchToMusicMode,
  ]
  
  override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey : Any]?, context: UnsafeMutableRawPointer?) {
    guard let keyPath, let change else { return }
    
    switch keyPath {
    case PK.enableToneMapping.rawValue,
      PK.enableToneMappingParamOverride.rawValue,
      PK.enableToneMappingTargetPeakOverride.rawValue,
      PK.toneMappingTargetPeak.rawValue,
      PK.loadIccProfile.rawValue,
      PK.toneMappingAlgorithm.rawValue,
      PK.toneMappingParamOverride.rawValue,
      PK.toneMappingTargetPeakOverride.rawValue:
      videoView.refreshEdrMode()
    case PK.themeMaterial.rawValue:
      if let newValue = change[.newKey] as? Int {
        setMaterial(Preference.Theme(rawValue: newValue))
      }
    case PK.showRemainingTime.rawValue:
      if let newValue = change[.newKey] as? Bool {
        rightLabel.mode = newValue ? .remaining : .duration
      }
    case PK.alwaysFloatOnTop.rawValue:
      if let newValue = change[.newKey] as? Bool {
        if player.info.state == .playing {
          setWindowFloatingOnTop(newValue)
        }
      }
    case PK.maxVolume.rawValue:
      if let newValue = change[.newKey] as? Int {
        volumeSlider.maxValue = Double(newValue)
        if player.mpv.getDouble(MPVOption.Audio.volume) > Double(newValue) {
          player.mpv.setDouble(MPVOption.Audio.volume, Double(newValue))
        }
      }
    case PK.useExactSeek.rawValue:
      if let newValue = change[.newKey] as? Int {
        useExactSeek = Preference.SeekOption(rawValue: newValue)!
      }
    case PK.relativeSeekAmount.rawValue:
      if let newValue = change[.newKey] as? Int {
        relativeSeekAmount = newValue.clamped(to: 1...5)
      }
    case PK.volumeScrollAmount.rawValue:
      if let newValue = change[.newKey] as? Int {
        volumeScrollAmount = newValue.clamped(to: 1...4)
      }
    case PK.playbackSpeedScrollAmount.rawValue:
      if let newValue = change[.newKey] as? Int {
        playbackSpeedScrollAmount = newValue.clamped(to: 1...4)
      }
    case PK.singleClickAction.rawValue:
      if let newValue = change[.newKey] as? Int {
        singleClickAction = Preference.MouseClickAction(rawValue: newValue)!
      }
    case PK.doubleClickAction.rawValue:
      if let newValue = change[.newKey] as? Int {
        doubleClickAction = Preference.MouseClickAction(rawValue: newValue)!
      }
    case PK.autoSwitchToMusicMode.rawValue:
      player.overrideAutoSwitchToMusicMode = false
    default:
      return
    }
  }

  var volumeSlider: NSSlider!
  var muteButton: VolumeButton!
  var playButton: NSButton!
  var playSlider: PlaySlider!
  var rightLabel: DurationDisplayTextField!
  var leftLabel: DurationDisplayTextField!

  /** Differentiate between single clicks and double clicks. */
  internal var singleClickTimer: Timer?
  internal var mouseExitEnterCount = 0

  // Scroll direction

  /** The direction of current scrolling event. */
  enum ScrollDirection {
    case horizontal
    case vertical
  }

  internal var scrollDirection: ScrollDirection?

  /** We need to pause the video when a user starts seeking by scrolling.
   This property records whether the video is paused initially so we can
   recover the status when scrolling finished. */
  private var wasPlayingBeforeSeeking = false
  
  /** Subclasses should set these value to true if the mouse is in some
   special views (e.g. volume slider, play slider) before calling
   `super.scrollWheel()` and set them back to false after calling
   `super.scrollWheel()`.*/
  internal var seekOverride = false
  internal var volumeOverride = false

  internal var mouseActionDisabledViews: [NSView?] {[]}

  /** This variable is true when the window ready to show but waiting for size from mpv.
   In the `notifyWindowVideoSizeChanged()` call, this variable will be checked and the
   window will be shown if this variable is true.
   */
  internal var pendingShow = false

  // MARK: - Initialization

  /// Builds the window's contents. Subclasses must call `super.setUpWindow()`.
  func setUpWindow() {
    loaded = true
    // Issue #5319 seemed to be triggered by the window not loading. Need to know when the window
    // has loaded to be able to debug such issues.
    log("Player window has been loaded")

    guard let window else { return }
    
    // Insert `menuActionHandler` into the responder chain
    menuActionHandler = MainMenuActionHandler(playerCore: player)
    let responder = window.nextResponder
    window.nextResponder = menuActionHandler
    menuActionHandler.nextResponder = responder
    
    window.initialFirstResponder = nil
    window.titlebarAppearsTransparent = true
    
    setMaterial(Preference.enum(for: .themeMaterial))
    
    addObserver(to: .default, forName: .iinaMediaTitleChanged, object: player) { [unowned self] _ in
        self.updateTitle()
    }

    self.playButton = NSButton(image: .sf("play.fill", withConfiguration: .playIconConfig)!,
                               target: self, action: #selector(playButtonAction))

    self.muteButton = VolumeButton(player: player, target: self, action: #selector(muteButtonAction))
    muteButton.size(width: 24, height: 24)

    self.volumeSlider = VolumeSlider()
    volumeSlider.translatesAutoresizingMaskIntoConstraints = false
    volumeSlider.refusesFirstResponder = true
    volumeSlider.controlSize = .mini
    volumeSlider.minValue = 0
    volumeSlider.maxValue = Double(Preference.integer(for: .maxVolume))
    volumeSlider.target = self
    volumeSlider.action = #selector(volumeSliderChanges)

    self.playSlider = PlaySlider()
    playSlider.translatesAutoresizingMaskIntoConstraints = false
    // Keep the timeline left-to-right so RTL layouts don't seek to the mirrored position (#6504).
    playSlider.userInterfaceLayoutDirection = .leftToRight
    playSlider.refusesFirstResponder = true
    playSlider.minValue = 0
    playSlider.maxValue = 100
    playSlider.target = self
    playSlider.action = #selector(playSliderChanges)

    self.leftLabel = DurationDisplayTextField(labelWithString: "-:--:--")
    self.rightLabel = DurationDisplayTextField(labelWithString: "-:--:--")
    [leftLabel, rightLabel].forEach { label in
      label!.translatesAutoresizingMaskIntoConstraints = false
      label!.controlSize = .mini
      label!.setContentHuggingPriority(.init(251), for: .horizontal)
      label!.wantsLayer = true
    }

    leftLabel.mode = .current
    rightLabel.mode = Preference.bool(for: .showRemainingTime) ? .remaining : .duration

    updateVolume()

    observedPrefKeys.forEach { key in
      UserDefaults.standard.addObserver(self, forKeyPath: key.rawValue, options: .new, context: nil)
    }

    addObserver(to: .default, forName: .iinaFileLoaded, object: player) { [unowned self] _ in
      self.updateTitle()
    }

    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { [unowned self] _ in
      if Preference.bool(for: .pauseWhenGoesToSleep) {
        self.player.pause()
      }
    }

    addObserver(to: .default, forName: NSScreen.colorSpaceDidChangeNotification, object: nil) { [unowned self] noti in
      player.refreshEdrMode()
    }
  }

  deinit {
    ObjcUtils.silenced {
      for key in self.observedPrefKeys {
        UserDefaults.standard.removeObserver(self, forKeyPath: key.rawValue)
      }
    }
  }

  internal func addObserver(to notificationCenter: NotificationCenter, forName name: Notification.Name, object: Any? = nil, using block: @escaping (Notification) -> Void) {
    notificationCenter.addObserver(forName: name, object: object, queue: .main, using: block)
  }

  internal func setMaterial(_ theme: Preference.Theme?) {
    guard let window, let theme else { return }

    window.appearance = NSAppearance(iinaTheme: theme)
    window.backgroundColor = window.effectiveAppearance.isDark ? .black : .white
  }

  // MARK: - Mouse / Trackpad events


  @discardableResult
  func handleKeyBinding(_ keyBinding: KeyMapping) -> Bool {
    if keyBinding.isIINACommand {
      // - IINA command
      if let iinaCommand = IINACommand(rawValue: keyBinding.rawAction) {
        handleIINACommand(iinaCommand)
        return true
      } else {
        log("Unknown iina command \(keyBinding.rawAction)", level: .error)
        return false
      }
    } else {
      // - mpv command
      guard let command = keyBinding.action.first else { return false }
      let returnValue: Int32
      // execute the command
      switch command {

      case MPVCommand.abLoop.rawValue:
        abLoop()
        returnValue = 0

      // we only handle playlist-next and platlist-prev without arguments
      case MPVCommand.playlistNext.rawValue where keyBinding.action.count == 1:
        player.navigateInPlaylist(nextMedia: true)
        returnValue = 0

      case MPVCommand.playlistPrev.rawValue where keyBinding.action.count == 1:
        player.navigateInPlaylist(nextMedia: false)
        returnValue = 0

      case MPVCommand.quit.rawValue:
        // Initiate application termination. AppKit requires this be done from the main thread,
        // however the main dispatch queue must not be used to avoid blocking the queue as per
        // instructions from Apple. IINA must support quitting being initiated by mpv as the user
        // could use mpv's IPC interface to send the quit command directly to mpv. However the
        // shutdown sequence is cleaner when initiated by IINA, so we do not send the quit command
        // to mpv and instead trigger the normal app termination sequence.
        RunLoop.main.perform(inModes: [.common]) {
          NSApp.terminate(nil)
        }
        returnValue = 0

      case MPVCommand.screenshot.rawValue:
        return player.screenshot(fromKeyBinding: keyBinding)

      default:
        returnValue = player.mpv.command(rawString: keyBinding.rawAction)
      }

      if returnValue == 0 {
        return true
      } else {
        log("Return value \(returnValue) when executing key command \(keyBinding.rawAction)", level: .error)
        return false
      }
    }
  }

  func abLoop() {
    player.abLoop()
    syncSlider()
  }

  func syncSlider() {
    let a = player.abLoopA
    playSlider.abLoopA.isHidden = a == 0
    playSlider.abLoopA.doubleValue = secondsToPercent(a)
    let b = player.abLoopB
    playSlider.abLoopB.isHidden = b == 0
    playSlider.abLoopB.doubleValue = secondsToPercent(b)
    playSlider.needsDisplay = true
  }

  /// Returns the percent of the total duration of the video the given position in seconds represents.
  ///
  /// The percentage returned must be considered an estimate that could change. The duration of the video is obtained from the
  /// [mpv](https://mpv.io/manual/stable/) `duration` property. The documentation for this property cautions that mpv
  /// is not always able to determine the duration and when it does return a duration it may be an estimate. If the duration is unknown
  /// this method will fallback to using the current playback position, if that is known. Otherwise this method will return zero.
  /// - Parameter seconds: Position in the video as seconds from start.
  /// - Returns: The percent of the video the given position represents.
  private func secondsToPercent(_ seconds: Double) -> Double {
    if let duration = player.info.videoDuration?.second {
      return duration == 0 ? 0 : seconds / duration * 100
    } else if let position = player.info.videoPosition?.second {
      return position == 0 ? 0 : seconds / position * 100
    } else {
      return 0
    }
  }

  override func keyDown(with event: NSEvent) {
    guard let press = KeyPress(event) else {
      super.keyDown(with: event)
      return
    }
    PluginInputManager.handle(
      input: .key(press.stroke), event: .keyDown, player: player, arguments: keyEventArgs(event),
      handler: { self.handleKeyPress(press) },
      defaultHandler: { super.keyDown(with: event) }
    )
  }

  func hasKeypadBinding(for stroke: KeyStroke) -> Bool {
    guard stroke.isKeypad, !AppDelegate.shared.menuController.isDisabled else { return false }
    return PlayerCore.keyBindings[stroke] != nil || pluginKeypadBinding(for: stroke) != nil
  }

  private func pluginKeypadBinding(for stroke: KeyStroke) -> JavascriptPluginMenuItem? {
    guard IINA_ENABLE_PLUGIN_SYSTEM else { return nil }
    func find(in items: [JavascriptPluginMenuItem]) -> JavascriptPluginMenuItem? {
      for item in items {
        if item.mpvKey?.stroke == stroke, item.action != nil { return item }
        if item.enabled, let match = find(in: item.items) { return match }
      }
      return nil
    }
    for plugin in player.plugins {
      if let item = find(in: plugin.allMenuItems) { return item }
    }
    return nil
  }

  private func handleKeyPress(_ press: KeyPress) -> Bool {
    let stroke = press.stroke
    if stroke.isKeypad, AppDelegate.shared.menuController.isDisabled { return false }
    if let binding = PlayerCore.keyBindings[stroke] {
      return handleKeyBinding(binding)
    }
    if stroke.isKeypad, let item = pluginKeypadBinding(for: stroke) {
      if item.enabled, !item.callAction() {
        log("Action of the menu item \"\(item.title)\" is not a function", level: .error)
      }
      return true
    }
    guard let fallback = press.keypadFallbackStroke, let binding = PlayerCore.keyBindings[fallback] else { return false }
    return handleKeyBinding(binding)
  }

  override func keyUp(with event: NSEvent) {
    guard let press = KeyPress(event) else {
      super.keyUp(with: event)
      return
    }
    PluginInputManager.handle(
      input: .key(press.stroke), event: .keyUp, player: player, arguments: keyEventArgs(event)
    )
  }

  override func mouseDown(with event: NSEvent) {
    PluginInputManager.handle(
      input: .button(.left), event: .mouseDown,
      player: player, arguments: mouseEventArgs(event)
    )
    // we don't call super here because before adding the plugin system,
    // MainWindowController didn't call super at all
  }

  override func mouseUp(with event: NSEvent) {
    guard !event.inAnyOf(mouseActionDisabledViews) else { return }

    PluginInputManager.handle(
      input: .button(.left), event: .mouseUp, player: player,
      arguments: mouseEventArgs(event), defaultHandler: { [self] in
      // default handler
      if event.clickCount == 1 {
        if doubleClickAction == .none {
          performMouseAction(singleClickAction)
        } else {
          singleClickTimer = Timer.scheduledTimer(timeInterval: NSEvent.doubleClickInterval, target: self, selector: #selector(performMouseActionLater), userInfo: singleClickAction, repeats: false)
          mouseExitEnterCount = 0
        }
      } else if event.clickCount == 2 {
        if let timer = singleClickTimer {
          timer.invalidate()
          singleClickTimer = nil
        }
        performMouseAction(doubleClickAction)
      }
    })
  }

  /// This method is provided soly for invoking plugin input handlers.
  func informPluginMouseDragged(with event: NSEvent) {
    PluginInputManager.handle(
      input: .button(.left), event: .mouseDrag, player: player,
      arguments: mouseEventArgs(event)
    )
  }

  override func rightMouseDown(with event: NSEvent) {
    PluginInputManager.handle(
      input: .button(.right), event: .mouseDown,
      player: player, arguments: mouseEventArgs(event)
    )
  }

  override func rightMouseUp(with event: NSEvent) {
    guard !event.inAnyOf(mouseActionDisabledViews) else { return }

    PluginInputManager.handle(
      input: .button(.right), event: .mouseUp, player: player,
      arguments: mouseEventArgs(event), defaultHandler: {
      self.performMouseAction(Preference.enum(for: .rightClickAction))
    })
  }

  override func otherMouseUp(with event: NSEvent) {
    guard !event.inAnyOf(mouseActionDisabledViews) else { return }
    
    PluginInputManager.handle(
      input: .button(.other), event: .mouseUp, player: player,
      arguments: mouseEventArgs(event), defaultHandler: {
      if event.type == .otherMouseUp {
        self.performMouseAction(Preference.enum(for: .middleClickAction))
      } else {
        super.otherMouseUp(with: event)
      }
    })
  }

  internal func performMouseAction(_ action: Preference.MouseClickAction) {
    switch action {
    case .pause:
      player.togglePause()
    default:
      break
    }
  }
  
  override func scrollWheel(with event: NSEvent) {
    let isMouse = event.phase.isEmpty
    let isTrackpadBegan = event.phase.contains(.began)
    let isTrackpadEnd = event.phase.contains(.ended)

    // determine direction

    if isMouse || isTrackpadBegan {
      if event.scrollingDeltaX != 0 {
        scrollDirection = .horizontal
      } else if event.scrollingDeltaY != 0 {
        scrollDirection = .vertical
      }
    } else if isTrackpadEnd {
      scrollDirection = nil
    }

    let scrollAction: Preference.ScrollAction
    if seekOverride {
      scrollAction = .seek
    } else if volumeOverride {
      scrollAction = .volume
    } else {
      scrollAction = scrollDirection == .horizontal ? horizontalScrollAction : verticalScrollAction
      // show volume popover when volume seek begins and hide on end
      if let miniPlayer = self as? MiniPlayerWindowController, scrollAction == .volume {
        miniPlayer.handleVolumePopover(isTrackpadBegan, isTrackpadEnd, isMouse)
      }
    }

    // pause video when seek begins

    if scrollAction == .seek && isTrackpadBegan {
      // record pause status
      if player.info.state == .playing {
        player.pause()
        wasPlayingBeforeSeeking = true
      }
    }

    if isTrackpadEnd && wasPlayingBeforeSeeking {
      // only resume playback when it was playing before seeking
      if wasPlayingBeforeSeeking {
        player.resume()
      }
      wasPlayingBeforeSeeking = false
    }

    // handle the delta value

    let isPrecise = event.hasPreciseScrollingDeltas
    let isNatural = event.isDirectionInvertedFromDevice

    var deltaX = isPrecise ? Double(event.scrollingDeltaX) : event.scrollingDeltaX.unifiedDouble
    var deltaY = isPrecise ? Double(event.scrollingDeltaY) : event.scrollingDeltaY.unifiedDouble * 2

    if isNatural {
      deltaY = -deltaY
    } else {
      deltaX = -deltaX
    }

    let delta = scrollDirection == .horizontal ? deltaX : deltaY

    // perform action
    
    switch scrollAction {
    case .seek:
      let seekAmount = (isMouse ? AppData.seekAmountMapMouse : AppData.seekAmountMap)[relativeSeekAmount] * delta
      player.seek(relativeSecond: seekAmount, option: useExactSeek)
    case .volume:
      // don't use precised delta for mouse
      let newVolume = player.info.volume + (isMouse ? delta : AppData.volumeMap[volumeScrollAmount] * delta)
      player.setVolume(newVolume)
      volumeSlider.doubleValue = newVolume
    case .playbackSpeed:
      let min = 0.05
      let max = 4.0
      let newSpeed = round(1000 * (player.info.playSpeed + (player.info.playSpeed * AppData.playbackSpeedMap[playbackSpeedScrollAmount] * delta)).clamped(to: min...max)) / 1000
      player.setSpeed(newSpeed)
    default:
      break
    }
  }

  /**
   Being called to perform single click action after timeout.

   - SeeAlso:
   mouseUp(with:)
   */
  @objc internal func performMouseActionLater(_ timer: Timer) {
    guard let action = timer.userInfo as? Preference.MouseClickAction else { return }
    if mouseExitEnterCount >= 2 && action == .hideOSC {
      // the counter being greater than or equal to 2 means that the mouse re-entered the window
      // `showUI()` must be called due to the movement in the window, thus `hideOSC` action should be cancelled
      return
    }
    performMouseAction(action)
  }
  
  // MARK: - Window delegate: Activeness status

  func windowDidBecomeMain(_ notification: Notification) {
    PlayerCore.lastActive = player
    NowPlayingInfoManager.shared.updateInfo(withTitle: true)
    AppDelegate.shared.menuController.updatePluginMenu()

    NotificationCenter.default.post(name: .iinaMainWindowChanged, object: true)
  }

  /// The window changed its occlusion state.
  ///
  /// If the entire window is now occluded then no action is needed. But if the window has become visible then the view may need to
  /// be drawn.
  /// - Note: The window [isVisible](https://developer.apple.com/documentation/appkit/nswindow/isvisible)
  ///     property is intentionally not used. That property is `true` even when the window is fully obscured. Instead the
  ///     [occlusionState](https://developer.apple.com/documentation/appkit/nswindow/occlusionstate-swift.property)
  ///     property is used as it will not indicate the window is visible when it is obscured by other windows.
  func windowDidChangeOcclusionState(_ notification: Notification) {
    guard let window, window.occlusionState.contains(.visible) else { return }
    forceDraw("window became visible")
  }

  func windowDidResignMain(_ notification: Notification) {
    NotificationCenter.default.post(name: .iinaMainWindowChanged, object: false)
  }

  func windowDidChangeScreen(_ notification: Notification) {
    videoView.updateDisplayLink()
  }

  // MARK: - UI

  func setupUI() {
    player.syncUI([.time, .playButton, .volume])
  }

  @objc
  func updateTitle() {
    fatalError("Must implement in the subclass")
  }
  
  func updateVolume() {
    volumeSlider.doubleValue = player.info.volume
    muteButton.update()
  }
  
  func updatePlayTime(withDuration: Bool, andProgressBar: Bool) {
    // IINA listens for changes to mpv properties such as chapter that can occur during file loading
    // resulting in this function being called before mpv has set its position and duration
    // properties. Confirm the window and file have been loaded.
    guard loaded, player.info.state.loaded else { return }
    // The mpv documentation for the duration property indicates mpv is not always able to determine
    // the video duration in which case the property is not available.
    guard let duration = player.info.videoDuration else {
      log("Video duration not available", level: .warning)
      return
    }
    guard let pos = player.info.videoPosition else {
      log("Video position not available", level: .warning)
      return
    }
    guard let remaining = player.info.videoRemaining else {
      log("Video remaining not available", level: .warning)
      return
    }
    [leftLabel, rightLabel].forEach { $0.updateText(with: duration, given: pos, and: remaining) }
    player.touchBarSupport.touchBarPosLabels.forEach { $0.updateText(with: duration, given: pos,
                                                                     and: remaining) }
    if andProgressBar {
      let percentage = (pos.second / duration.second) * 100
      playSlider.doubleValue = percentage
      player.touchBarSupport.touchBarPlaySlider?.setDoubleValueSafely(percentage)
    }
  }
  
  func updatePlayButtonState(paused: Bool) {
    guard loaded else { return }
    playButton.image = .sf(paused ? "play.fill" : "pause.fill", withConfiguration: .playIconConfig)
  }

  /** This method will not set `isOntop`! */
  func setWindowFloatingOnTop(_ onTop: Bool, updateOnTopStatus: Bool = true) {
    guard let window else { return }
    window.level = onTop ? .iinaFloating : .normal
    if (updateOnTopStatus) {
      self.isOntop = onTop
    }
  }

  func handleVideoSizeChange() {
    fatalError("Must implement in the subclass")
  }

  /// Force a draw, if needed.
  ///
  /// If a video is actively being played then there is no need to force a draw as the view is actively being drawn. Otherwise the view
  /// must be drawn. Video tracks can be images or cover art. Even when there isn't a video track drawing sometimes must be forced
  /// to clear a previous image, such as when an audio only file is played in the main window after it was used to play a video.
  /// - Parameters:
  ///   - reason: Reason for forcing drawing.
  ///   - always: Draw even when playback is in progress and there isn't a video track. Used to clear any previous image.
  func forceDraw(_ reason: String, always: Bool = false) {
    guard player.info.state.active else { return }
    if !always {
      let notVideo = player.info.currentTrack(.video)?.isImage ?? true
      guard player.info.state == .paused || notVideo else { return }
    }
    log("Forcing drawing, \(reason)")
    videoView.videoLayer.update(force: true)
  }

  // MARK: - OSD

  /// Show a message in the on screen display.
  /// - Parameters:
  ///   - message: The `OSDMessage` to display.
  ///   - autoHide: If `true` (the default) the message will be hidden after a timeout.
  ///   - forcedTimeout: Timeout after which the message will be hidden (overrides user configured timeout).
  ///   - accessoryView: Custom view to display (if not supplied normal OSD views are used).
  ///   - context: Additional information associated with the message.
  /// - Attention: Do not call `displayOSD` directly, call `PlayerCore.sendOSD` instead.
  /// - Important: As per Apple's [Internationalization and Localization Guide](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPInternational/SupportingRight-To-LeftLanguages/SupportingRight-To-LeftLanguages.html)
  ///     timeline indicators should not flip in a right-to-left language. Thus OSD messages referencing a position within the video
  ///     must always use a left to right layout.
  func displayOSD(_ message: OSDMessage, autoHide: Bool = true, forcedTimeout: Float? = nil, accessoryView: NSView? = nil, context: Any? = nil) {
    guard player.displayOSD || message.alwaysEnabled, !isShowingPersistentOSD else { return }

    if hideOSDTimer != nil {
      hideOSDTimer!.invalidate()
      hideOSDTimer = nil
    }
    if osdAnimationState != .shown {
      osdAnimationState = .shown  /// set this before calling `refreshSyncUITimer()`
      player.refreshSyncUITimer()
    } else {
      osdAnimationState = .shown
    }

    osdView.updateViews(fromMessage: message, player: player)

    osdView.alphaValue = 1
    osdView.isHidden = false
    osdView.layoutSubtreeIfNeeded()

    if let accessoryView {
      isShowingPersistentOSD = true
      if context != nil {
        osdContext = context
      }

      let heightConstraint = NSLayoutConstraint(item: accessoryView, attribute: .height, relatedBy: .greaterThanOrEqual, toItem: nil, attribute: .notAnAttribute, multiplier: 1, constant: 300)
      heightConstraint.priority = .defaultLow
      heightConstraint.isActive = true

      osdView.addAccessoryView(accessoryView)

      // enlarge window if too small
      let winFrame = window!.frame
      var newFrame = winFrame
      if (winFrame.height < 300) {
        newFrame = winFrame.centeredResize(to: winFrame.size.satisfyMinSizeWithSameAspectRatio(NSSize(width: 500, height: 300)))
      }

      accessoryView.wantsLayer = true
      accessoryView.layer?.opacity = 0

      NSAnimationContext.runAnimationGroup({ context in
        context.duration = AccessibilityPreferences.adjustedDuration(0.3)
        context.allowsImplicitAnimation = true
        window!.setFrame(newFrame, display: true)
        osdView.layoutSubtreeIfNeeded()
      }, completionHandler: {
        accessoryView.layer?.opacity = 1
      })
    }

    if autoHide {
      let timeout = forcedTimeout ?? Preference.float(for: .osdAutoHideTimeout)
      hideOSDTimer = Timer.scheduledTimer(timeInterval: TimeInterval(timeout), target: self, selector: #selector(self.hideOSD), userInfo: nil, repeats: false)
    }
  }

  @objc
  func hideOSD() {
    guard let osdView else { return }
    NSAnimationContext.runAnimationGroup({ (context) in
      self.osdAnimationState = .willHide
      context.duration = OSDAnimationDuration
      osdView.animator().alphaValue = 0
    }) {
      if self.osdAnimationState == .willHide {
        self.osdAnimationState = .hidden
        osdView.isHidden = true
        osdView.removeAccessoryView()
      }
    }
    isShowingPersistentOSD = false
    osdContext = nil
    player.refreshSyncUITimer()
  }

  // MARK: - IBActions

  @IBAction func volumeSliderChanges(_ sender: NSSlider) {
    let value = sender.doubleValue
    if Preference.double(for: .maxVolume) > 100, value > 100 && value < 101 {
      NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
    }
    player.setVolume(value)
  }

  @IBAction func playButtonAction(_ sender: NSButton) {
    player.info.state == .paused ? player.resume() : player.pause()
  }

  @IBAction func muteButtonAction(_ sender: NSButton) {
    player.toggleMute()
  }

  @IBAction func playSliderChanges(_ sender: NSSlider) {
    guard player.info.state.active else { return }
    let percentage = 100 * sender.doubleValue / sender.maxValue
    player.seek(percent: percentage, forceExact: !followGlobalSeekTypeWhenAdjustSlider)
  }

  internal func handleIINACommand(_ cmd: IINACommand) {
    switch cmd {
    case .openFile:
      AppDelegate.shared.openFile(self)
    case .openURL:
      AppDelegate.shared.openURL(self)
    case .saveCurrentPlaylist:
      menuActionHandler.menuSavePlaylist()
    case .showCurrentFileInFinder:
      menuActionHandler.menuShowCurrentFileInFinder()
    case .deleteCurrentFile:
      menuActionHandler.menuDeleteCurrentFile()
    case .deleteCurrentFileHard:
      menuActionHandler.menuDeleteCurrentFileHard()
    case .flip:
      menuActionHandler.menuToggleFlip()
    case .mirror:
      menuActionHandler.menuToggleMirror()
    case .findOnlineSubs:
      menuActionHandler.menuFindOnlineSub()
    case .saveDownloadedSub:
      menuActionHandler.saveDownloadedSub()
    default:
      break
    }
  }

  // MARK: - Utils

  func log(_ message: @autoclosure () -> String, level: Logger.Level = .debug) {
    Logger.log(message, level: level, subsystem: subsystem)
  }
}


fileprivate func mouseEventArgs(_ event: NSEvent) -> [[String: Any]] {
  return [[
    "x": event.locationInWindow.x,
    "y": event.locationInWindow.y,
    "clickCount": event.clickCount,
    "pressure": event.pressure
  ] as [String : Any]]
}

fileprivate func keyEventArgs(_ event: NSEvent) -> [[String: Any]] {
  return [[
    "x": event.locationInWindow.x,
    "y": event.locationInWindow.y,
    "isRepeat": event.isARepeat
  ] as [String : Any]]
}
