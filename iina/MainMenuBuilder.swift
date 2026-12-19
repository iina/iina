//
//  MainMenuBuilder.swift
//  iina
//

import Cocoa

/// Builds the application's main menu.
///
/// Menus are declared with `MenuItemsBuilder`, so `if`, `if #available` and `for` can be used inside them. Everything
/// about an item is declared in place:
/// - its action, tag, flags and key binding (`keyBinding(iina:)`, `keyBinding(mpv:...)`);
/// - how it updates when its menu opens (`title(_:)`, `isChecked(_:)`, `onUpdate(_:)`);
/// - for a submenu, how its content updates (`onOpen(_:)`, `checkedItems(_:)`, `rebuild(on:_:)`).
///
/// Only the menus that `MenuController` also updates at other times are assigned to its properties, with
/// `storeSubmenu(in:)`.
@MainActor
struct MainMenuBuilder {
  let appDelegate: AppDelegate
  let menuController: MenuController

  private var mc: MenuController { menuController }

  func makeMainMenu() -> NSMenu {
    menu(nil) {
      appMenu()
      fileMenu()
      editMenu()
      playbackMenu()
      videoMenu()
      audioMenu()
      subtitlesMenu()
      pluginMenu()
      windowMenu()
      helpMenu()
    }
  }

  // MARK: - IINA

  private func appMenu() -> NSMenuItem {
    submenu("mainmenu.iina") {
      item("mainmenu.iina.about_iina", #selector(AppDelegate.showAboutWindow(_:)), target: appDelegate)
      item("mainmenu.iina.check_for_updates", #selector(AppDelegate.checkForUpdates(_:)), target: appDelegate)
      separator()
      item("mainmenu.iina.preferences", #selector(AppDelegate.showPreferences(_:)), target: appDelegate, keyEquivalent: ",")
      separator()
      submenu("mainmenu.iina.services", registerAs: \.servicesMenu)
      separator()
      item("mainmenu.iina.hide_iina", #selector(NSApplication.hide(_:)), keyEquivalent: "h")
      item("mainmenu.iina.hide_others", #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h", modifiers: [.option, .command])
      item("mainmenu.iina.show_all", #selector(NSApplication.unhideAllApplications(_:)))
      separator()
      item("mainmenu.iina.quit_iina", #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }
  }

  // MARK: - File

  private func fileMenu() -> NSMenuItem {
    let showNewWindow = Preference.bool(for: .enableCmdN)
    return submenu("mainmenu.file") {
      item("mainmenu.file.open", #selector(AppDelegate.openFile(_:)), target: appDelegate, keyEquivalent: "o")
        .title { L(Preference.bool(for: .alwaysOpenInNewWindow) ? "mainmenu.file.open_in_new_window" : "mainmenu.file.open") }
      item("mainmenu.file.open_in_new_window", #selector(AppDelegate.openFile(_:)), target: appDelegate, keyEquivalent: "o", modifiers: [.option, .command], tag: 1)
        .alternate()
        .title { L(Preference.bool(for: .alwaysOpenInNewWindow) ? "mainmenu.file.open" : "mainmenu.file.open_in_new_window") }
      item("mainmenu.file.open_url", #selector(AppDelegate.openURL(_:)), target: appDelegate, keyEquivalent: "O", modifiers: [.shift, .command])
        .title { L(Preference.bool(for: .alwaysOpenInNewWindow) ? "mainmenu.file.open_url_in_new_window" : "mainmenu.file.open_url") }
      item("mainmenu.file.open_url_in_new_window", #selector(AppDelegate.openURL(_:)), target: appDelegate, keyEquivalent: "O", modifiers: [.option, .shift, .command], tag: 1)
        .alternate()
        .title { L(Preference.bool(for: .alwaysOpenInNewWindow) ? "mainmenu.file.open_url" : "mainmenu.file.open_url_in_new_window") }
      submenu("mainmenu.file.open_recent") {
        // NSDocumentController finds the Open Recent menu through this item.
        item("mainmenu.file.open_recent.clear_menu", #selector(NSDocumentController.clearRecentDocuments(_:)))
      }
      separator()
        .hidden(!showNewWindow)
      item("mainmenu.file.new_window", #selector(AppDelegate.menuNewWindow(_:)), target: appDelegate, keyEquivalent: "n")
        .hidden(!showNewWindow)
      separator()
      item("mainmenu.file.playback_history", #selector(AppDelegate.showHistoryWindow(_:)), target: appDelegate, keyEquivalent: "H", modifiers: [.shift, .command])
      separator()
      item("mainmenu.file.show_current_file_in_finder", #selector(MainMenuActionHandler.menuShowCurrentFileInFinder(_:)))
        .keyBinding(iina: .showCurrentFileInFinder)
      item("mainmenu.file.delete_current_file", #selector(MainMenuActionHandler.menuDeleteCurrentFile(_:)))
        .keyBinding(iina: .deleteCurrentFile)
      item("mainmenu.file.save_current_playlist", #selector(MainMenuActionHandler.menuSavePlaylist(_:)))
        .keyBinding(iina: .saveCurrentPlaylist)
      separator()
      item("mainmenu.file.close", #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
      // Holds extra items for key bindings whose action is already bound to another menu item.
      submenu("mainmenu.file.other_actions_from_key_bindings")
        .hidden()
        .storeSubmenu(in: &mc.otherKeyBindingsMenu)
    }
  }

  // MARK: - Edit

  private func editMenu() -> NSMenuItem {
    submenu("mainmenu.edit") {
      item("mainmenu.edit.undo", Selector(("undo:")), keyEquivalent: "z")
      item("mainmenu.edit.redo", Selector(("redo:")), keyEquivalent: "Z")
      separator()
      item("mainmenu.edit.cut", #selector(NSText.cut(_:)), keyEquivalent: "x", tag: 601)
      item("mainmenu.edit.copy", #selector(NSText.copy(_:)), keyEquivalent: "c", tag: 602)
      item("mainmenu.edit.paste", #selector(NSText.paste(_:)), keyEquivalent: "v", tag: 603)
      item("mainmenu.edit.delete", #selector(NSText.delete(_:)), keyEquivalent: "\u{8}", modifiers: [], tag: 604)
      item("mainmenu.edit.select_all", #selector(NSText.selectAll(_:)), keyEquivalent: "a")
      separator()
      submenu("mainmenu.edit.transformations") {
        item("mainmenu.edit.transformations.make_upper_case", #selector(NSResponder.uppercaseWord(_:)))
        item("mainmenu.edit.transformations.make_lower_case", #selector(NSResponder.lowercaseWord(_:)))
        item("mainmenu.edit.transformations.capitalize", #selector(NSResponder.capitalizeWord(_:)))
      }
      submenu("mainmenu.edit.speech") {
        item("mainmenu.edit.speech.start_speaking", #selector(NSTextView.startSpeaking(_:)))
        item("mainmenu.edit.speech.stop_speaking", #selector(NSTextView.stopSpeaking(_:)))
      }
    }
  }

  // MARK: - Playback

  private func playbackMenu() -> NSMenuItem {
    submenu("mainmenu.playback") {
      item("mainmenu.playback.pause", #selector(MainMenuActionHandler.menuTogglePause(_:)))
        .keyBinding(mpv: "cycle", "pause")
        .title { PlayerCore.active.info.state == .paused ? Constants.String.resume : Constants.String.pause }
      item("mainmenu.playback.stop_and_clear_playlists", #selector(MainMenuActionHandler.menuStop(_:)))
        .keyBinding(mpv: "stop")
      separator()
      // Seeking
      item("mainmenu.playback.step_forward_5s", #selector(MainMenuActionHandler.menuStep(_:)))
        .keyBinding(mpv: "seek", "5", range: 5.0...60.0, titleFormatKey: "menu.seek_forward")
      item("mainmenu.playback.next_frame", #selector(MainMenuActionHandler.menuStepFrame(_:)))
        .alternate()
        .keyBinding(mpv: "frame-step")
      item("mainmenu.playback.step_backward_5s", #selector(MainMenuActionHandler.menuStep(_:)), tag: 1)
        .keyBinding(mpv: "seek", "-5", range: -60.0...(-5.0), titleFormatKey: "menu.seek_backward")
      item("mainmenu.playback.previous_frame", #selector(MainMenuActionHandler.menuStepFrame(_:)), tag: 1)
        .alternate()
        .keyBinding(mpv: "frame-back-step")
      item("mainmenu.playback.jump_to_beginning", #selector(MainMenuActionHandler.menuJumpToBegin(_:)))
      item("mainmenu.playback.jump_to", #selector(MainMenuActionHandler.menuJumpTo(_:)), keyEquivalent: "j")
      separator()
      // Speed
      item("mainmenu.playback.speed")
        .disabled()
        .title { String(format: NSLocalizedString("menu.speed", comment: "Speed:"), PlayerCore.active.info.playSpeed.groupedStringUpTo6Decimals) }
      item("mainmenu.playback.speed_up_to_2x", #selector(MainMenuActionHandler.menuChangeSpeed(_:)))
        .keyBinding(mpv: "multiply", "speed", "2.0", range: 1.5...3.0, titleFormatKey: "menu.speed_up")
      item("mainmenu.playback.speed_up_to_1_1x", #selector(MainMenuActionHandler.menuChangeSpeed(_:)), tag: 2)
        .alternate()
        .keyBinding(mpv: "multiply", "speed", "1.1", range: 1.01...1.49, titleFormatKey: "menu.speed_up")
      item("mainmenu.playback.speed_down_to_0_5x", #selector(MainMenuActionHandler.menuChangeSpeed(_:)), tag: 1)
        .keyBinding(mpv: "multiply", "speed", "0.5", range: 0...0.7, titleFormatKey: "menu.speed_down")
      item("mainmenu.playback.speed_down_to_0_9x", #selector(MainMenuActionHandler.menuChangeSpeed(_:)), tag: 3)
        .alternate()
        .keyBinding(mpv: "multiply", "speed", "0.9", range: 0.71...0.99, titleFormatKey: "menu.speed_down")
      item("mainmenu.playback.reset_speed", #selector(MainMenuActionHandler.menuChangeSpeed(_:)), tag: 5)
        .keyBinding(mpv: "set", "speed", "1.0", numeric: true)
      separator()
      // Screenshot
      item("mainmenu.playback.take_a_screenshot", #selector(MainMenuActionHandler.menuSnapshot(_:)), keyEquivalent: "S", modifiers: [.shift, .command])
        .keyBinding(mpv: "screenshot")
      item("mainmenu.playback.go_to_screenshot_folder", #selector(AppDelegate.menuOpenScreenshotFolder(_:)))
      item("mainmenu.playback.advanced_screenshot")
        .hidden()
      separator()
      // Loop, playlist and chapters
      item("mainmenu.playback.a_b_loop", #selector(MainMenuActionHandler.menuABLoop(_:)))
        .keyBinding(mpv: "ab-loop")
        .isChecked { PlayerCore.active.isABLoopActive }
      item("mainmenu.playback.file_loop", #selector(MainMenuActionHandler.menuFileLoop(_:)))
        .keyBinding(mpv: "cycle-values", "loop", "\"inf\"", "\"no\"")
        .isChecked { PlayerCore.active.getLoopMode() == .file }
      separator()
      item("mainmenu.playback.show_playlist_panel", #selector(MainWindowController.menuShowPlaylistPanel(_:)))
        .keyBinding(iina: .playlistPanel)
        .title { isPlaylistPanelShowing(.playlist) ? Constants.String.hidePlaylistPanel : Constants.String.playlistPanel }
      item("mainmenu.playback.playlist_loop", #selector(MainMenuActionHandler.menuPlaylistLoop(_:)))
        .isChecked { PlayerCore.active.getLoopMode() == .playlist }
      submenu("mainmenu.playback.playlist")
        .onOpen(mc.updatePlaylist)
      separator()
      item("mainmenu.playback.next_media", #selector(MainMenuActionHandler.menuNextMedia(_:)))
        .keyBinding(mpv: "playlist-next")
      item("mainmenu.playback.previous_media", #selector(MainMenuActionHandler.menuPreviousMedia(_:)))
        .keyBinding(mpv: "playlist-prev")
      separator()
      item("mainmenu.playback.show_chapters_panel", #selector(MainWindowController.menuShowChaptersPanel(_:)))
        .keyBinding(iina: .chapterPanel)
        .title { isPlaylistPanelShowing(.chapters) ? Constants.String.hideChaptersPanel : Constants.String.chaptersPanel }
      submenu("mainmenu.playback.chapters")
        .onOpen(mc.updateChapterList)
      separator()
      item("mainmenu.playback.next_chapter", #selector(MainMenuActionHandler.menuNextChapter(_:)))
        .keyBinding(mpv: "add", "chapter", "1")
      item("mainmenu.playback.previous_chapter", #selector(MainMenuActionHandler.menuPreviousChapter(_:)))
        .keyBinding(mpv: "add", "chapter", "-1")
    }
  }

  // MARK: - Video

  private func videoMenu() -> NSMenuItem {
    submenu("mainmenu.video") {
      item("mainmenu.video.show_video_panel", #selector(MainWindowController.menuShowVideoQuickSettings(_:)))
        .keyBinding(iina: .videoPanel)
        .title { isQuickSettingsShowing(.video) ? Constants.String.hideVideoPanel : Constants.String.videoPanel }
      separator()
      item("mainmenu.video.cycle_video_tracks", #selector(MainMenuActionHandler.menuCycleTrack(_:)), tag: 0)
        .keyBinding(mpv: "cycle", "video")
      submenu("mainmenu.video.video_track")
        .onOpen { mc.updateTracks(forMenu: $0, type: .video) }
      separator()
      // Window size; the tag is the size option handled by `menuChangeWindowSize(_:)`.
      item("mainmenu.video.half_size", #selector(MainWindowController.menuChangeWindowSize(_:)), tag: 0)
        .keyBinding(mpv: "set", "window-scale", "0.5", numeric: true)
      item("mainmenu.video.normal_size", #selector(MainWindowController.menuChangeWindowSize(_:)), tag: 1)
        .keyBinding(mpv: "set", "window-scale", "1", numeric: true)
      item("mainmenu.video.normal_size_retina", #selector(MainWindowController.menuChangeWindowSize(_:)), keyEquivalent: "1", modifiers: [.option, .command], tag: -1)
        .hidden()
        .alternate()
      item("mainmenu.video.double_size", #selector(MainWindowController.menuChangeWindowSize(_:)), tag: 2)
        .keyBinding(mpv: "set", "window-scale", "2", numeric: true)
      item("mainmenu.video.fit_to_screen", #selector(MainWindowController.menuChangeWindowSize(_:)), tag: 3)
        .keyBinding(iina: .fitToScreen)
      separator()
      item("mainmenu.video.bigger_size", #selector(MainWindowController.menuChangeWindowSize(_:)), tag: 11)
        .keyBinding(iina: .biggerWindow)
      item("mainmenu.video.smaller_size", #selector(MainWindowController.menuChangeWindowSize(_:)), tag: 10)
        .keyBinding(iina: .smallerWindow)
      separator()
      // Screen
      item("mainmenu.video.enter_picture_in_picture", #selector(MainWindowController.menuTogglePIP(_:)))
        .keyBinding(iina: .togglePIP)
        .title { PlayerCore.active.mainWindow.pipStatus == .inPIP ? Constants.String.exitPIP : Constants.String.pip }
      item("mainmenu.video.enter_full_screen", #selector(MainWindowController.menuToggleFullScreen(_:)))
        .keyBinding(mpv: "cycle", "fullscreen")
        .title { PlayerCore.active.mainWindow.fsState.isFullscreen ? Constants.String.exitFullScreen : Constants.String.fullScreen }
      item("mainmenu.video.float_on_top", #selector(MainWindowController.menuAlwaysOnTop(_:)))
        .keyBinding(mpv: "cycle", "ontop")
        .isChecked {
          let player = PlayerCore.active
          return player.isInMiniPlayer ? player.miniPlayer.isOntop : player.mainWindow.isOntop
        }
      item("mainmenu.video.lock_window_aspect_ratio", #selector(MainWindowController.menuLockAspectRatio(_:)))
        .isChecked { !Preference.unlockWindowAspectRatio }
        .onUpdate { $0.isEnabled = Preference.bool(for: .edgeToEdgeVideo) }
      if #available(macOS 13, *) {
        item("mainmenu.video.live_text", #selector(MainWindowController.menuToggleLiveText(_:)))
          .keyBinding(iina: .liveText)
          .isChecked { Preference.isLiveTextEnabled }
      } else {
        item("mainmenu.video.live_text")
          .hidden()
      }
      separator()
      item("mainmenu.video.enter_music_mode", #selector(MainWindowController.menuSwitchToMiniPlayer(_:)))
        .keyBinding(iina: .toggleMusicMode)
        .title { PlayerCore.active.isInMiniPlayer ? Constants.String.exitMiniPlayer : Constants.String.miniPlayer }
      separator()
      // `representedObject` is set separately from the title, since `Constants.String.default` etc. may be localized.
      submenu("mainmenu.video.aspect_ratio") {
        item(verbatim: Constants.String.default, #selector(MainMenuActionHandler.menuChangeAspect(_:)), object: "Default")
        for aspect in AppData.aspects {
          item(verbatim: aspect, #selector(MainMenuActionHandler.menuChangeAspect(_:)), object: aspect)
        }
      }
      .checkedItems { PlayerCore.active.info.unsureAspect == $0.representedObject as? String }
      submenu("mainmenu.video.crop") {
        item(verbatim: Constants.String.none, #selector(MainMenuActionHandler.menuChangeCrop(_:)), object: "None")
        for aspect in AppData.aspects {
          item(verbatim: aspect, #selector(MainMenuActionHandler.menuChangeCrop(_:)), object: aspect)
        }
        separator()
        item(verbatim: Constants.String.custom, #selector(MainMenuActionHandler.menuChangeCrop(_:)), object: "Custom")
      }
      .checkedItems { PlayerCore.active.info.unsureCrop == $0.representedObject as? String }
      submenu("mainmenu.video.rotation") {
        for rotation in AppData.rotations {
          item(verbatim: "\(rotation)\(Constants.String.degree)", #selector(MainMenuActionHandler.menuChangeRotation(_:)), object: rotation)
        }
      }
      .checkedItems { PlayerCore.active.info.rotation == $0.representedObject as? Int }
      submenu("mainmenu.video.flip") {
        item("mainmenu.video.flip.horizontal_mirror", #selector(MainMenuActionHandler.menuToggleMirror(_:)))
          .keyBinding(iina: .mirror)
          .isChecked { PlayerCore.active.info.mirrorFilter != nil }
        item("mainmenu.video.flip.vertical_flip", #selector(MainMenuActionHandler.menuToggleFlip(_:)))
          .keyBinding(iina: .flip)
          .isChecked { PlayerCore.active.info.flipFilter != nil }
      }
      item("mainmenu.video.deinterlace", #selector(MainMenuActionHandler.menuToggleDeinterlace(_:)))
        .isChecked { PlayerCore.active.info.deinterlace }
      item("mainmenu.video.delogo", #selector(MainWindowController.menuSetDelogo(_:)))
        .isChecked { PlayerCore.active.info.delogoFilter != nil }
      separator()
      item("mainmenu.video.video_filters", #selector(AppDelegate.showVideoFilterWindow(_:)), keyEquivalent: "F", modifiers: [.shift, .command])
      submenu("mainmenu.video.saved_video_filters")
        .rebuild(on: .savedVideoFilters) { mc.updateSavedFilters($0, type: MPVProperty.vf) }
        .onOpen { mc.updateSavedFilterStates($0, type: MPVProperty.vf) }
    }
  }

  // MARK: - Audio

  private func audioMenu() -> NSMenuItem {
    submenu("mainmenu.audio") {
      item("mainmenu.audio.show_audio_panel", #selector(MainWindowController.menuShowAudioQuickSettings(_:)))
        .keyBinding(iina: .audioPanel)
        .title { isQuickSettingsShowing(.audio) ? Constants.String.hideAudioPanel : Constants.String.audioPanel }
      separator()
      item("mainmenu.audio.cycle_audio_tracks", #selector(MainMenuActionHandler.menuCycleTrack(_:)), tag: 1)
        .keyBinding(mpv: "cycle", "audio")
      submenu("mainmenu.audio.audio_track")
        .onOpen { mc.updateTracks(forMenu: $0, type: .audio) }
      item("mainmenu.audio.load_external_audio", #selector(MainMenuActionHandler.menuLoadExternalAudio(_:)))
      separator()
      // Volume
      item("mainmenu.audio.volume")
        .disabled()
        .title {
          let info = PlayerCore.active.info
          let format = info.isMuted ? NSLocalizedString("menu.volume_muted", comment: "Volume: (Muted)") : NSLocalizedString("menu.volume", comment: "Volume:")
          return String(format: format, info.volume.groupedStringUpTo6Decimals)
        }
      item("mainmenu.audio.volume_plus_5_percent", #selector(MainMenuActionHandler.menuChangeVolume(_:)), tag: 10)
        .keyBinding(mpv: "add", "volume", "5", range: 5.0...10.0, titleFormatKey: "menu.volume_up")
      item("mainmenu.audio.volume_plus_1_percent", #selector(MainMenuActionHandler.menuChangeVolume(_:)), tag: 1)
        .alternate()
        .keyBinding(mpv: "add", "volume", "1", range: 1.0...2.0, titleFormatKey: "menu.volume_up")
      item("mainmenu.audio.volume_minus_5_percent", #selector(MainMenuActionHandler.menuChangeVolume(_:)), tag: 10)
        .keyBinding(mpv: "add", "volume", "-5", range: -10.0...(-5.0), titleFormatKey: "menu.volume_down")
      item("mainmenu.audio.volume_minus_1_percent", #selector(MainMenuActionHandler.menuChangeVolume(_:)), tag: 1)
        .alternate()
        .keyBinding(mpv: "add", "volume", "-1", range: -2.0...(-1.0), titleFormatKey: "menu.volume_down")
      item("mainmenu.audio.mute", #selector(MainMenuActionHandler.menuToggleMute(_:)))
        .keyBinding(mpv: "cycle", "mute")
        .isChecked { PlayerCore.active.info.isMuted }
      separator()
      // Audio delay
      item("mainmenu.audio.audio_delay")
        .disabled()
        .title { String(format: NSLocalizedString("menu.audio_delay", comment: "Audio Delay:"), PlayerCore.active.info.audioDelay.groupedStringUpTo6Decimals) }
      item("mainmenu.audio.audio_delay_plus_0_5s", #selector(MainMenuActionHandler.menuChangeAudioDelay(_:)))
        .keyBinding(mpv: "add", "audio-delay", "0.5", titleFormatKey: "menu.audio_delay_up")
      item("mainmenu.audio.audio_delay_plus_0_1s", #selector(MainMenuActionHandler.menuChangeAudioDelay(_:)))
        .alternate()
        .keyBinding(mpv: "add", "audio-delay", "0.1", titleFormatKey: "menu.audio_delay_up")
      item("mainmenu.audio.audio_delay_minus_0_5s", #selector(MainMenuActionHandler.menuChangeAudioDelay(_:)))
        .keyBinding(mpv: "add", "audio-delay", "-0.5", titleFormatKey: "menu.audio_delay_down")
      item("mainmenu.audio.audio_delay_minus_0_1s", #selector(MainMenuActionHandler.menuChangeAudioDelay(_:)))
        .alternate()
        .keyBinding(mpv: "add", "audio-delay", "-0.1", titleFormatKey: "menu.audio_delay_down")
      item("mainmenu.audio.reset_audio_delay", #selector(MainMenuActionHandler.menuResetAudioDelay(_:)))
        .keyBinding(mpv: "set", "audio-delay", "0", numeric: true)
      separator()
      submenu("mainmenu.audio.audio_device")
        .onOpen(mc.updateAudioDevice)
      separator()
      item("mainmenu.audio.audio_filters", #selector(AppDelegate.showAudioFilterWindow(_:)), keyEquivalent: "G", modifiers: [.shift, .command])
      submenu("mainmenu.audio.saved_audio_filters")
        .rebuild(on: .savedAudioFilters) { mc.updateSavedFilters($0, type: MPVProperty.af) }
        .onOpen { mc.updateSavedFilterStates($0, type: MPVProperty.af) }
    }
  }

  // MARK: - Subtitles

  private func subtitlesMenu() -> NSMenuItem {
    submenu("mainmenu.subtitles") {
      item("mainmenu.subtitles.show_subtitles_panel", #selector(MainWindowController.menuShowSubQuickSettings(_:)))
        .keyBinding(iina: .subPanel)
        .title { isQuickSettingsShowing(.sub) ? Constants.String.hideSubtitlesPanel : Constants.String.subtitlesPanel }
      separator()
      item("mainmenu.subtitles.cycle_subtitles", #selector(MainMenuActionHandler.menuCycleTrack(_:)), tag: 2)
        .keyBinding(mpv: "cycle", "sub")
      submenu("mainmenu.subtitles.subtitle")
        .onOpen { mc.updateTracks(forMenu: $0, type: .sub) }
      item("mainmenu.subtitles.hide_subtitles", #selector(MainMenuActionHandler.menuToggleSubVisibility(_:)))
        .keyBinding(mpv: "cycle", "sub-visibility")
        .title { PlayerCore.active.info.isSubVisible ? Constants.String.hideSubtitles : Constants.String.showSubtitles }
      submenu("mainmenu.subtitles.secondary_subtitle")
        .onOpen { mc.updateTracks(forMenu: $0, type: .secondSub) }
      item("mainmenu.subtitles.hide_secondary_subtitles", #selector(MainMenuActionHandler.menuToggleSecondSubVisibility(_:)))
        .keyBinding(mpv: "cycle", "secondary-sub-visibility")
        .title { PlayerCore.active.info.isSecondSubVisible ? Constants.String.hideSecondSubtitles : Constants.String.showSecondSubtitles }
      item("mainmenu.subtitles.load_external_subtitle", #selector(MainMenuActionHandler.menuLoadExternalSub(_:)))
      separator()
      item("mainmenu.subtitles.find_online_subtitles", #selector(MainMenuActionHandler.menuFindOnlineSub(_:)))
        .keyBinding(iina: .findOnlineSubs)
        .title {
          let providerID = Preference.string(for: .onlineSubProvider) ?? OnlineSubtitle.Providers.openSub.id
          return String(format: Constants.String.findOnlineSubtitles, OnlineSubtitle.Providers.nameForID(providerID))
        }
      submenu("mainmenu.subtitles.find_online_subtitles_from")
        .onOpen(mc.updateOnlineSubSourceMenu)
      item("mainmenu.subtitles.save_downloaded_subtitle", #selector(MainMenuActionHandler.saveDownloadedSub(_:)))
        .keyBinding(iina: .saveDownloadedSub)
      separator()
      submenu("mainmenu.subtitles.encoding") {
        // The first encoding is Auto, separated from the others.
        if let auto = AppData.encodings.first {
          item(verbatim: auto.title, #selector(MainMenuActionHandler.menuSetSubEncoding(_:)), object: auto.code)
          separator()
        }
        for encoding in AppData.encodings.dropFirst() {
          item(verbatim: encoding.title, #selector(MainMenuActionHandler.menuSetSubEncoding(_:)), object: encoding.code)
        }
      }
      .checkedItems { PlayerCore.active.info.subEncoding == $0.representedObject as? String }
      separator()
      // Text size
      item("mainmenu.subtitles.scale_up", #selector(MainMenuActionHandler.menuChangeSubScale(_:)), tag: 5)
        .keyBinding(mpv: "multiply", "sub-scale", "1.1", range: 1.01...1.49)
      item("mainmenu.subtitles.scale_down", #selector(MainMenuActionHandler.menuChangeSubScale(_:)), tag: -5)
        .keyBinding(mpv: "multiply", "sub-scale", "0.9", range: 0.71...0.99)
      item("mainmenu.subtitles.reset_subtitle_scale", #selector(MainMenuActionHandler.menuChangeSubScale(_:)))
        .keyBinding(mpv: "set", "sub-scale", "1", numeric: true)
      separator()
      // Subtitle delay
      item("mainmenu.subtitles.subtitle_delay")
        .disabled()
        .title { String(format: NSLocalizedString("menu.sub_delay", comment: "Subtitle Delay:"), PlayerCore.active.info.subDelay.groupedStringUpTo6Decimals) }
      item("mainmenu.subtitles.subtitle_delay_plus_0_5s", #selector(MainMenuActionHandler.menuChangeSubDelay(_:)))
        .keyBinding(mpv: "add", "sub-delay", "0.5", titleFormatKey: "menu.sub_delay_up")
      item("mainmenu.subtitles.subtitle_delay_plus_0_1s", #selector(MainMenuActionHandler.menuChangeSubDelay(_:)))
        .alternate()
        .keyBinding(mpv: "add", "sub-delay", "0.1", titleFormatKey: "menu.sub_delay_up")
      item("mainmenu.subtitles.subtitle_delay_minus_0_5s", #selector(MainMenuActionHandler.menuChangeSubDelay(_:)))
        .keyBinding(mpv: "add", "sub-delay", "-0.5", titleFormatKey: "menu.sub_delay_down")
      item("mainmenu.subtitles.subtitle_delay_minus_0_1s", #selector(MainMenuActionHandler.menuChangeSubDelay(_:)))
        .alternate()
        .keyBinding(mpv: "add", "sub-delay", "-0.1", titleFormatKey: "menu.sub_delay_down")
      item("mainmenu.subtitles.reset_subtitle_delay", #selector(MainMenuActionHandler.menuResetSubDelay(_:)))
        .keyBinding(mpv: "set", "sub-delay", "0", numeric: true)
      separator()
      item("mainmenu.subtitles.font", #selector(MainMenuActionHandler.menuSubFont(_:)))
    }
  }

  // MARK: - Plugin

  private func pluginMenu() -> NSMenuItem {
    if IINA_ENABLE_PLUGIN_SYSTEM {
      // Plugins enable and disable their own items.
      return submenu("mainmenu.plugin", autoenablesItems: false)
        .onOpen { _ in
          PlayerCore.active.events.emit(.menuUpdate)
          mc.updatePluginMenu()
        }
        .storeSubmenu(in: &mc.pluginMenu)
    } else {
      return submenu("mainmenu.plugin")
        .hidden()
        .storeSubmenu(in: &mc.pluginMenu)
    }
  }

  // MARK: - Window

  private func windowMenu() -> NSMenuItem {
    submenu("mainmenu.window", registerAs: \.windowsMenu) {
      item("mainmenu.window.minimize", #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
      item("mainmenu.window.zoom", #selector(NSWindow.performZoom(_:)))
      separator()
        .hidden()
      item("mainmenu.window.custom_touch_bar", #selector(NSApplication.toggleTouchBarCustomizationPalette(_:)))
        .hidden()
      separator()
      item("mainmenu.window.inspector", #selector(MainMenuActionHandler.menuShowInspector(_:)), keyEquivalent: "i")
      item("mainmenu.window.log_viewer", #selector(AppDelegate.showLogWindow(_:)), target: appDelegate, keyEquivalent: "l", modifiers: [.control, .command])
      separator()
      item("mainmenu.window.bring_all_to_front", #selector(NSApplication.arrangeInFront(_:)))
    }
  }

  // MARK: - Help

  private func helpMenu() -> NSMenuItem {
    submenu("mainmenu.help", registerAs: \.helpMenu) {
      item("mainmenu.help.iina_help", #selector(AppDelegate.helpAction(_:)), target: appDelegate, keyEquivalent: "?")
      item("mainmenu.help.dump_debug_info", #selector(AppDelegate.dumpDebugInfo(_:)), target: appDelegate, modifiers: .option)
        .alternate()
      separator()
      item("mainmenu.help.release_highlights", #selector(AppDelegate.showHighlights(_:)), target: appDelegate)
      separator()
      item("mainmenu.help.github", #selector(AppDelegate.githubAction(_:)), target: appDelegate)
      item("mainmenu.help.website", #selector(AppDelegate.websiteAction(_:)), target: appDelegate)
    }
  }

  // MARK: - Player state

  /// Whether the active player's playlist panel is visible and shows `tab`.
  private func isPlaylistPanelShowing(_ tab: SidebarViewController.TabType) -> Bool {
    let player = PlayerCore.active
    let isVisible = player.isInMiniPlayer ? player.miniPlayer.isPlaylistVisible : player.mainWindow.sidebars.isShowing(.playlist)
    return isVisible && player.mainWindow.sidebars.playlistView.currentTab == tab
  }

  /// Whether the active player's quick settings panel is visible and shows `tab`.
  private func isQuickSettingsShowing(_ tab: SidebarViewController.TabType) -> Bool {
    let sidebars = PlayerCore.active.mainWindow.sidebars
    return sidebars.isShowing(.settings) && sidebars.quickSettingView.currentTab == tab
  }

  // MARK: - Factories

  private func L(_ key: String) -> String { NSLocalizedString(key, comment: "") }

  private func menu(_ titleKey: String?, @MenuItemsBuilder _ content: () -> [NSMenuItem]) -> UpdatingMenu {
    let menu = UpdatingMenu(title: titleKey.map(L) ?? "")
    menu.delegate = menuController
    content().forEach(menu.addItem)
    return menu
  }

  /// A menu item with a submenu.
  ///
  /// Use `onOpen(_:)`, `checkedItems(_:)` and `rebuild(on:_:)` on the result to update the submenu's content.
  /// - Parameters:
  ///   - systemMenu: The `NSApplication` property to register the submenu with (Services, Window, Help).
  ///   - autoenablesItems: Whether the submenu automatically enables and disables its items.
  private func submenu(_ titleKey: String,
                       registerAs systemMenu: ReferenceWritableKeyPath<NSApplication, NSMenu?>? = nil,
                       autoenablesItems: Bool = true,
                       @MenuItemsBuilder _ content: () -> [NSMenuItem] = { [] }) -> NSMenuItem {
    let submenu = menu(titleKey, content)
    submenu.autoenablesItems = autoenablesItems
    if let systemMenu {
      // AppKit manages these menus; they don't need `MenuController` as delegate.
      submenu.delegate = nil
      NSApp[keyPath: systemMenu] = submenu
    }
    let item = NSMenuItem(title: submenu.title, action: nil, keyEquivalent: "")
    item.submenu = submenu
    return item
  }

  private func item(_ titleKey: String, _ action: Selector? = nil, target: AnyObject? = nil,
                    keyEquivalent: String = "", modifiers: NSEvent.ModifierFlags = .command,
                    tag: Int = 0) -> MainMenuItem {
    let item = MainMenuItem(title: L(titleKey), action: action, keyEquivalent: keyEquivalent)
    item.keyEquivalentModifierMask = modifiers
    item.target = target
    item.tag = tag
    return item
  }

  /// An item with a title that is not a localization key, and a `representedObject`.
  private func item(verbatim title: String, _ action: Selector?, object: Any?) -> NSMenuItem {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
    item.representedObject = object
    return item
  }

  private func separator() -> NSMenuItem {
    NSMenuItem.separator()
  }
}

// MARK: - Result builder

/// Collects the items of a menu. Supports `if`, `if`/`else`, `if #available` and `for`.
@resultBuilder
enum MenuItemsBuilder {
  static func buildExpression(_ item: NSMenuItem) -> [NSMenuItem] { [item] }
  static func buildExpression(_ items: [NSMenuItem]) -> [NSMenuItem] { items }
  static func buildBlock(_ components: [NSMenuItem]...) -> [NSMenuItem] { components.flatMap { $0 } }
  static func buildOptional(_ component: [NSMenuItem]?) -> [NSMenuItem] { component ?? [] }
  static func buildEither(first component: [NSMenuItem]) -> [NSMenuItem] { component }
  static func buildEither(second component: [NSMenuItem]) -> [NSMenuItem] { component }
  static func buildArray(_ components: [[NSMenuItem]]) -> [NSMenuItem] { components.flatMap { $0 } }
  static func buildLimitedAvailability(_ component: [NSMenuItem]) -> [NSMenuItem] { component }
}

// MARK: - Modifiers

fileprivate extension NSMenuItem {
  /// Assigns this item's submenu to `reference` (usually a `MenuController` property) and returns the item.
  func storeSubmenu(in reference: inout NSMenu?) -> Self {
    reference = submenu
    return self
  }

  /// Calls `update` with this item's submenu whenever the submenu is about to open.
  func onOpen(_ update: @escaping @MainActor (NSMenu) -> Void) -> Self {
    updatingSubmenu.onOpen = update
    return self
  }

  /// Whenever this item's submenu is about to open, checks each of its items for which `isChecked` returns `true`
  /// and unchecks the others.
  func checkedItems(_ isChecked: @escaping @MainActor (NSMenuItem) -> Bool) -> Self {
    updatingSubmenu.isItemChecked = isChecked
    return self
  }

  /// Fills this item's submenu with `rebuild` now, and again whenever the preference `key` changes.
  ///
  /// For menus whose items have key equivalents, which must be up to date before the menu is ever opened.
  func rebuild(on key: Preference.Key, _ rebuild: @escaping @MainActor (NSMenu) -> Void) -> Self {
    let menu = updatingSubmenu
    let observer = Preference.Observer()
    // Runs synchronously: `runNow` fires on the caller (main), and preference KVO fires on the
    // writing thread, which is always main. Must stay synchronous so key equivalents exist up front.
    observer.add(key, runNow: true) { [unowned menu] _ in
      MainActor.assumeIsolated { rebuild(menu) }
    }
    menu.preferenceObserver = observer
    return self
  }

  private var updatingSubmenu: UpdatingMenu {
    guard let menu = submenu as? UpdatingMenu else {
      fatalError("Submenu modifiers require a submenu created by MainMenuBuilder")
    }
    return menu
  }

  func hidden(_ isHidden: Bool = true) -> Self {
    self.isHidden = isHidden
    return self
  }

  func alternate() -> Self {
    isAlternate = true
    return self
  }

  func disabled() -> Self {
    isEnabled = false
    return self
  }
}

fileprivate extension MainMenuItem {
  /// Calls `update` with this item whenever the menu containing it is about to open.
  func onUpdate(_ update: @escaping @MainActor (NSMenuItem) -> Void) -> Self {
    updates.append(update)
    return self
  }

  /// Sets this item's title from `makeTitle` whenever the menu containing it is about to open.
  func title(_ makeTitle: @escaping @MainActor () -> String) -> Self {
    onUpdate { $0.title = makeTitle() }
  }

  /// Checks or unchecks this item whenever the menu containing it is about to open.
  func isChecked(_ condition: @escaping @MainActor () -> Bool) -> Self {
    onUpdate { $0.state = condition() ? .on : .off }
  }

  /// Takes this item's key equivalent from the key binding for an IINA command.
  func keyBinding(iina command: IINACommand) -> Self {
    declaredKeyBinding = MenuKeyBinding(isIINACommand: true, action: [command.rawValue],
                                        normalizeLastNum: false, numRange: nil, titleFormatKey: nil)
    return self
  }

  /// Takes this item's key equivalent from the key binding for an mpv command.
  /// - Parameters:
  ///   - command: The command and its arguments, e.g. `"add", "volume", "5"`.
  ///   - numeric: Whether the last argument is compared as a number (`"1"` matches `"1.0"`). Implied by `range` and
  ///     `titleFormatKey`.
  ///   - range: A key binding whose last argument is in this range also matches; the item then uses that value.
  ///   - titleFormatKey: Localization key of a format string for the title, filled in with the matched value.
  func keyBinding(mpv command: String..., numeric: Bool = false, range: ClosedRange<Double>? = nil,
                  titleFormatKey: String? = nil) -> Self {
    declaredKeyBinding = MenuKeyBinding(isIINACommand: false, action: command,
                                        normalizeLastNum: numeric || range != nil || titleFormatKey != nil,
                                        numRange: range, titleFormatKey: titleFormatKey)
    return self
  }
}
