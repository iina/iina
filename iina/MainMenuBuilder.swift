//
//  MainMenuBuilder.swift
//  iina
//
//  Created by Yuze Jiang on 2026/12/26.
//  Copyright © 2026 lhc. All rights reserved.
//

import Cocoa
import Sparkle

fileprivate let ui = UIHelper(scope: "mainmenu")
fileprivate var activePlayer: PlayerCore { PlayerCore.active }

private final class MainMenu: NSMenu {
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    // If a keypad shortcut (e.g. Meta+KP3) also has a corresponding non-keypad
    // version (Meta+3) in the menu, AppKit will consume it.
    // We skip handling the event in thia case and send it to the next object
    // in the responder chain.
    if let window = event.window, let controller = window.windowController as? PlayerWindowController,
       window.attachedSheet == nil, NSApp.modalWindow == nil,
       let press = KeyPress(event), controller.hasKeypadBinding(for: press.stroke) {
      return false
    }
    return super.performKeyEquivalent(with: event)
  }
}

@MainActor
struct MainMenuBuilder {
  let appDelegate: AppDelegate
  private var mc: MenuController { appDelegate.menuController }

  /// The result must be kept alive, since the wrappers are the menus' delegates.
  func makeMainMenu() -> MenuWrapper {
    MenuWrapper(MainMenu(), controller: mc) {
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

  // MARK: - Menus

  private func appMenu() -> MenuWrapper {
    menu("iina") {
      item("iina.about_iina",
           #selector(AppDelegate.showAboutWindow(_:)),
           target: appDelegate)
      item("iina.check_for_updates",
           #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
           target: appDelegate.updaterController)
      separator()
      item("iina.preferences",
           #selector(AppDelegate.showPreferences(_:)),
           target: appDelegate,
           keyEquivalent: ",")

      separator()

      menu("iina.services", systemMenu: \.servicesMenu)
      separator()
      item("iina.hide_iina",
           #selector(NSApplication.hide(_:)),
           keyEquivalent: "h")
      item("iina.hide_others",
           #selector(NSApplication.hideOtherApplications(_:)),
           keyEquivalent: "h",
           modifiers: [.option, .command])
      item("iina.show_all",
           #selector(NSApplication.unhideAllApplications(_:)))

      separator()

      item("iina.quit_iina",
           #selector(NSApplication.terminate(_:)),
           keyEquivalent: "q")
    }
  }

  private func fileMenu() -> MenuWrapper {
    let enableCmdN = Preference.bool(for: .enableCmdN)
    return menu("file") {
      item("file.open",
           #selector(AppDelegate.openFile(_:)),
           target: appDelegate,
           keyEquivalent: "o")
        .title {
          ui.localized(Preference.bool(for: .alwaysOpenInNewWindow) ? "file.open_in_new_window" : "file.open")
        }
      item("file.open_in_new_window",
           #selector(AppDelegate.openFile(_:)),
           target: appDelegate,
           keyEquivalent: "o",
           modifiers: [.option, .command],
           tag: 1)
        .alternate()
        .title {
          ui.localized(Preference.bool(for: .alwaysOpenInNewWindow) ? "file.open" : "file.open_in_new_window")
        }
      item("file.open_url",
           #selector(AppDelegate.openURL(_:)),
           target: appDelegate,
           keyEquivalent: "O",
           modifiers: [.shift, .command])
        .title {
          ui.localized(Preference.bool(for: .alwaysOpenInNewWindow) ?
                       "file.open_url_in_new_window" : "file.open_url")
        }
      item("file.open_url_in_new_window",
           #selector(AppDelegate.openURL(_:)),
           target: appDelegate,
           keyEquivalent: "O",
           modifiers: [.option, .shift, .command],
           tag: 1)
        .alternate()
        .title {
          ui.localized(Preference.bool(for: .alwaysOpenInNewWindow) ?
                       "file.open_url" : "file.open_url_in_new_window")
        }
      menu("file.open_recent") {
        item("file.open_recent.clear_menu",
             #selector(NSDocumentController.clearRecentDocuments(_:)))
      }
      .recentDocumentsMenu()

      separator()
        .hidden(!enableCmdN)

      item("file.new_window",
           #selector(AppDelegate.menuNewWindow(_:)),
           target: appDelegate,
           keyEquivalent: "n")
        .hidden(!enableCmdN)

      separator()

      item("file.playback_history",
           #selector(AppDelegate.showHistoryWindow(_:)),
           target: appDelegate,
           keyEquivalent: "H",
           modifiers: [.shift, .command])

      separator()

      item("file.show_current_file_in_finder",
           #selector(MainMenuActionHandler.menuShowCurrentFileInFinder(_:)))
        .keyBinding(iina: .showCurrentFileInFinder)
      item("file.delete_current_file",
           #selector(MainMenuActionHandler.menuDeleteCurrentFile(_:)))
        .keyBinding(iina: .deleteCurrentFile)
      item("file.save_current_playlist",
           #selector(MainMenuActionHandler.menuSavePlaylist(_:)))
        .keyBinding(iina: .saveCurrentPlaylist)

      separator()

      item("file.close",
           #selector(NSWindow.performClose(_:)),
           keyEquivalent: "w")

      // Holds extra items for key bindings whose action is already bound to another menu item.
      menu("file.other_actions_from_key_bindings", use: mc.otherKeyBindingsMenu)
        .hidden()
    }
  }

  private func editMenu() -> MenuWrapper {
    menu("edit") {
      item("edit.undo",
           Selector(("undo:")),
           keyEquivalent: "z")
      item("edit.redo",
           Selector(("redo:")),
           keyEquivalent: "Z")

      separator()

      item("edit.cut",
           #selector(NSText.cut(_:)),
           keyEquivalent: "x")
      item("edit.copy",
           #selector(NSText.copy(_:)),
           keyEquivalent: "c")
      item("edit.paste",
           #selector(NSText.paste(_:)),
           keyEquivalent: "v")
      item("edit.delete",
           #selector(NSText.delete(_:)),
           keyEquivalent: String(Unicode.Scalar(NSBackspaceCharacter)!),
           modifiers: [])
      item("edit.select_all",
           #selector(NSText.selectAll(_:)),
           keyEquivalent: "a")

      separator()

      menu("edit.transformations") {
        item("edit.transformations.make_upper_case",
             #selector(NSResponder.uppercaseWord(_:)))
        item("edit.transformations.make_lower_case",
             #selector(NSResponder.lowercaseWord(_:)))
        item("edit.transformations.capitalize",
             #selector(NSResponder.capitalizeWord(_:)))
      }
      menu("edit.speech") {
        item("edit.speech.start_speaking",
             #selector(NSTextView.startSpeaking(_:)))
        item("edit.speech.stop_speaking",
             #selector(NSTextView.stopSpeaking(_:)))
      }
    }
  }

  private func playbackMenu() -> MenuWrapper {
    menu("playback") {
      item("playback.pause",
           #selector(MainMenuActionHandler.menuTogglePause(_:)))
        .keyBinding(mpv: "cycle", "pause")
        .title {
          activePlayer.info.state == .paused ? Constants.String.resume : Constants.String.pause
        }
      item("playback.stop_and_clear_playlists",
           #selector(MainMenuActionHandler.menuStop(_:)))
        .keyBinding(mpv: "stop")

      separator()

      // Seeking
      item("playback.step_forward_5s",
           #selector(MainMenuActionHandler.menuStep(_:)))
        .keyBinding(mpv: "seek", "5", range: 5.0...60.0, l10nKey: "menu.seek_forward")
      item("playback.next_frame",
           #selector(MainMenuActionHandler.menuStepFrame(_:)))
        .alternate()
        .keyBinding(mpv: "frame-step")
      item("playback.step_backward_5s",
           #selector(MainMenuActionHandler.menuStep(_:)),
           tag: 1)
        .keyBinding(mpv: "seek", "-5", range: -60.0...(-5.0), l10nKey: "menu.seek_backward")
      item("playback.previous_frame",
           #selector(MainMenuActionHandler.menuStepFrame(_:)),
           tag: 1)
        .alternate()
        .keyBinding(mpv: "frame-back-step")
      item("playback.jump_to_beginning",
           #selector(MainMenuActionHandler.menuJumpToBegin(_:)))
      item("playback.jump_to",
           #selector(MainMenuActionHandler.menuJumpTo(_:)),
           keyEquivalent: "j")

      separator()

      // Speed
      header { UIHelper.shared.localized("menu.speed", activePlayer.info.playSpeed.groupedStringUpTo6Decimals) }
      item("playback.speed_up_to_2x",
           #selector(MainMenuActionHandler.menuChangeSpeed(_:)))
        .keyBinding(mpv: "multiply", "speed", "2.0", range: 1.5...3.0, l10nKey: "menu.speed_up")
      item("playback.speed_up_to_1_1x",
           #selector(MainMenuActionHandler.menuChangeSpeed(_:)),
           tag: 2)
        .alternate()
        .keyBinding(mpv: "multiply", "speed", "1.1", range: 1.01...1.49, l10nKey: "menu.speed_up")
      item("playback.speed_down_to_0_5x",
           #selector(MainMenuActionHandler.menuChangeSpeed(_:)),
           tag: 1)
        .keyBinding(mpv: "multiply", "speed", "0.5", range: 0...0.7, l10nKey: "menu.speed_down")
      item("playback.speed_down_to_0_9x",
           #selector(MainMenuActionHandler.menuChangeSpeed(_:)),
           tag: 3)
        .alternate()
        .keyBinding(mpv: "multiply", "speed", "0.9", range: 0.71...0.99, l10nKey: "menu.speed_down")
      item("playback.reset_speed",
           #selector(MainMenuActionHandler.menuChangeSpeed(_:)),
           tag: 5)
        .keyBinding(mpv: "set", "speed", "1.0", numeric: true)

      separator()

      // Screenshot
      item("playback.take_a_screenshot",
           #selector(MainMenuActionHandler.menuSnapshot(_:)),
           keyEquivalent: "S",
           modifiers: [.shift, .command])
        .keyBinding(mpv: "screenshot")
      item("playback.go_to_screenshot_folder",
           #selector(AppDelegate.menuOpenScreenshotFolder(_:)))
      item("playback.advanced_screenshot")
        .hidden()

      separator()

      // Loop, playlist and chapters
      item("playback.a_b_loop",
           #selector(MainMenuActionHandler.menuABLoop(_:)))
        .keyBinding(mpv: "ab-loop")
        .checked { activePlayer.isABLoopActive }
      item("playback.file_loop",
           #selector(MainMenuActionHandler.menuFileLoop(_:)))
        .keyBinding(mpv: "cycle-values", "loop", "\"inf\"", "\"no\"")
        .checked { activePlayer.getLoopMode() == .file }

      separator()

      item("playback.show_playlist_panel",
           #selector(MainWindowController.menuShowPlaylistPanel(_:)))
        .keyBinding(iina: .playlistPanel)
        .title {
          activePlayer.isPlaylistVisible(tab: .playlist) ? Constants.String.hidePlaylistPanel : Constants.String.playlistPanel
        }
      item("playback.playlist_loop",
           #selector(MainMenuActionHandler.menuPlaylistLoop(_:)))
        .checked { activePlayer.getLoopMode() == .playlist }
      menu("playback.playlist")
        .onUpdate(mc.updatePlaylist)

      separator()

      item("playback.next_media",
           #selector(MainMenuActionHandler.menuNextMedia(_:)))
        .keyBinding(mpv: "playlist-next")
      item("playback.previous_media",
           #selector(MainMenuActionHandler.menuPreviousMedia(_:)))
        .keyBinding(mpv: "playlist-prev")

      separator()

      item("playback.show_chapters_panel",
           #selector(MainWindowController.menuShowChaptersPanel(_:)))
        .keyBinding(iina: .chapterPanel)
        .title {
          activePlayer.isPlaylistVisible(tab: .chapters) ? Constants.String.hideChaptersPanel : Constants.String.chaptersPanel
        }
      menu("playback.chapters")
        .onUpdate(mc.updateChapterList)

      separator()

      item("playback.next_chapter",
           #selector(MainMenuActionHandler.menuNextChapter(_:)))
        .keyBinding(mpv: "add", "chapter", "1")
      item("playback.previous_chapter",
           #selector(MainMenuActionHandler.menuPreviousChapter(_:)))
        .keyBinding(mpv: "add", "chapter", "-1")
    }
  }

  private func videoMenu() -> MenuWrapper {
    menu("video") {
      item("video.show_video_panel",
           #selector(MainWindowController.menuShowVideoQuickSettings(_:)))
        .keyBinding(iina: .videoPanel)
        .title {
          activePlayer.mainWindow.sidebars.isShowing(.settings, tab: .video) ? Constants.String.hideVideoPanel : Constants.String.videoPanel
        }

      separator()

      item("video.cycle_video_tracks",
           #selector(MainMenuActionHandler.menuCycleTrack(_:)),
           tag: 0)
        .keyBinding(mpv: "cycle", "video")
      menu("video.video_track")
        .onUpdate { mc.updateTracks(forMenu: $0, type: .video) }

      separator()

      // The tag is the size option handled by `menuChangeWindowSize(_:)`.
      item("video.half_size",
           #selector(MainWindowController.menuChangeWindowSize(_:)),
           tag: 0)
        .keyBinding(mpv: "set", "window-scale", "0.5", numeric: true)
      item("video.normal_size",
           #selector(MainWindowController.menuChangeWindowSize(_:)),
           tag: 1)
        .keyBinding(mpv: "set", "window-scale", "1", numeric: true)
      item("video.normal_size_retina",
           #selector(MainWindowController.menuChangeWindowSize(_:)),
           keyEquivalent: "1",
           modifiers: [.option, .command],
           tag: -1)
        .hidden()
        .alternate()
      item("video.double_size",
           #selector(MainWindowController.menuChangeWindowSize(_:)),
           tag: 2)
        .keyBinding(mpv: "set", "window-scale", "2", numeric: true)
      item("video.fit_to_screen",
           #selector(MainWindowController.menuChangeWindowSize(_:)),
           tag: 3)
        .keyBinding(iina: .fitToScreen)
      separator()
      item("video.bigger_size",
           #selector(MainWindowController.menuChangeWindowSize(_:)),
           tag: 11)
        .keyBinding(iina: .biggerWindow)
      item("video.smaller_size",
           #selector(MainWindowController.menuChangeWindowSize(_:)),
           tag: 10)
        .keyBinding(iina: .smallerWindow)

      separator()

      // Screen
      item("video.enter_picture_in_picture",
           #selector(MainWindowController.menuTogglePIP(_:)))
        .keyBinding(iina: .togglePIP)
        .title {
          activePlayer.mainWindow.pipStatus == .inPIP ? Constants.String.exitPIP : Constants.String.pip
        }
      item("video.enter_full_screen",
           #selector(MainWindowController.menuToggleFullScreen(_:)))
        .keyBinding(mpv: "cycle", "fullscreen")
        .title {
          activePlayer.mainWindow.fsState.isFullscreen ? Constants.String.exitFullScreen : Constants.String.fullScreen
        }
      item("video.float_on_top",
           #selector(MainWindowController.menuAlwaysOnTop(_:)))
        .keyBinding(mpv: "cycle", "ontop")
        .checked {
          let player = activePlayer
          return player.isInMiniPlayer ? player.miniPlayer.isOntop : player.mainWindow.isOntop
        }
      item("video.lock_window_aspect_ratio",
           #selector(MainWindowController.menuLockAspectRatio(_:)))
        .checked { !Preference.unlockWindowAspectRatio }
        .onUpdate { $0.isEnabled = Preference.bool(for: .edgeToEdgeVideo) }
      if Preference.isLiveTextAvailable {
        item("video.live_text",
             #selector(MainWindowController.menuToggleLiveText(_:)))
          .keyBinding(iina: .liveText)
          .checked { Preference.isLiveTextEnabled }
      }

      separator()

      item("video.enter_music_mode",
           #selector(MainWindowController.menuSwitchToMiniPlayer(_:)))
        .keyBinding(iina: .toggleMusicMode)
        .title {
          activePlayer.isInMiniPlayer ? Constants.String.exitMiniPlayer : Constants.String.miniPlayer
        }
      separator()

      // `representedObject` is set separately from the title, since `Constants.String.default` etc. may be localized.
      menu("video.aspect_ratio") {
        item(verbatim: Constants.String.default,
             #selector(MainMenuActionHandler.menuChangeAspect(_:)),
             object: "Default")
        for aspect in AppData.aspects {
          item(verbatim: aspect,
               #selector(MainMenuActionHandler.menuChangeAspect(_:)),
               object: aspect)
        }
      }
      .itemChecked { activePlayer.info.unsureAspect == $0.representedObject as? String }
      menu("video.crop") {
        item(verbatim: Constants.String.none,
             #selector(MainMenuActionHandler.menuChangeCrop(_:)),
             object: "None")
        for aspect in AppData.aspects {
          item(verbatim: aspect,
               #selector(MainMenuActionHandler.menuChangeCrop(_:)),
               object: aspect)
        }
        separator()
        item(verbatim: Constants.String.custom,
             #selector(MainMenuActionHandler.menuChangeCrop(_:)),
             object: "Custom")
      }
      .itemChecked { activePlayer.info.unsureCrop == $0.representedObject as? String }
      menu("video.rotation") {
        for rotation in AppData.rotations {
          item(verbatim: "\(rotation)\(Constants.String.degree)",
               #selector(MainMenuActionHandler.menuChangeRotation(_:)),
               object: rotation)
        }
      }
      .itemChecked { activePlayer.info.rotation == $0.representedObject as? Int }
      menu("video.flip") {
        item("video.flip.horizontal_mirror",
             #selector(MainMenuActionHandler.menuToggleMirror(_:)))
          .keyBinding(iina: .mirror)
          .checked { activePlayer.info.mirrorFilter != nil }
        item("video.flip.vertical_flip",
             #selector(MainMenuActionHandler.menuToggleFlip(_:)))
          .keyBinding(iina: .flip)
          .checked { activePlayer.info.flipFilter != nil }
      }
      item("video.deinterlace",
           #selector(MainMenuActionHandler.menuToggleDeinterlace(_:)))
        .checked { activePlayer.info.deinterlace }
      item("video.delogo",
           #selector(MainWindowController.menuSetDelogo(_:)))
        .checked { activePlayer.info.delogoFilter != nil }

      separator()

      item("video.video_filters",
           #selector(AppDelegate.showVideoFilterWindow(_:)),
           keyEquivalent: "F",
           modifiers: [.shift, .command])
      menu("video.saved_video_filters")
        .rebuild(on: .savedVideoFilters) { mc.updateSavedFilters($0, type: MPVProperty.vf) }
        .onUpdate {
          mc.updateSavedFilterStates($0, type: MPVProperty.vf)
        }
    }
  }

  private func audioMenu() -> MenuWrapper {
    menu("audio") {
      item("audio.show_audio_panel",
           #selector(MainWindowController.menuShowAudioQuickSettings(_:)))
        .keyBinding(iina: .audioPanel)
        .title { activePlayer.mainWindow.sidebars.isShowing(.settings, tab: .audio) ? Constants.String.hideAudioPanel : Constants.String.audioPanel }

      separator()

      item("audio.cycle_audio_tracks",
           #selector(MainMenuActionHandler.menuCycleTrack(_:)),
           tag: 1)
        .keyBinding(mpv: "cycle", "audio")
      menu("audio.audio_track")
        .onUpdate { mc.updateTracks(forMenu: $0, type: .audio) }
      item("audio.load_external_audio",
           #selector(MainMenuActionHandler.menuLoadExternalAudio(_:)))

      separator()

      // Volume
      header {
        let info = activePlayer.info
        let key = info.isMuted ? "menu.volume_muted" : "menu.volume"
        return UIHelper.shared.localized(key, info.volume.groupedStringUpTo6Decimals)
      }
      item("audio.volume_plus_5_percent",
           #selector(MainMenuActionHandler.menuChangeVolume(_:)),
           tag: 10)
        .keyBinding(mpv: "add", "volume", "5", range: 5.0...10.0, l10nKey: "menu.volume_up")
      item("audio.volume_plus_1_percent",
           #selector(MainMenuActionHandler.menuChangeVolume(_:)),
           tag: 1)
        .alternate()
        .keyBinding(mpv: "add", "volume", "1", range: 1.0...2.0, l10nKey: "menu.volume_up")
      item("audio.volume_minus_5_percent",
           #selector(MainMenuActionHandler.menuChangeVolume(_:)),
           tag: 10)
        .keyBinding(mpv: "add", "volume", "-5", range: -10.0...(-5.0), l10nKey: "menu.volume_down")
      item("audio.volume_minus_1_percent",
           #selector(MainMenuActionHandler.menuChangeVolume(_:)),
           tag: 1)
        .alternate()
        .keyBinding(mpv: "add", "volume", "-1", range: -2.0...(-1.0), l10nKey: "menu.volume_down")
      item("audio.mute",
           #selector(MainMenuActionHandler.menuToggleMute(_:)))
        .keyBinding(mpv: "cycle", "mute")
        .checked { activePlayer.info.isMuted }

      separator()

      // Audio delay
      header {
        UIHelper.shared.localized("menu.audio_delay", activePlayer.info.audioDelay.groupedStringUpTo6Decimals)
      }
      item("audio.audio_delay_plus_0_5s",
           #selector(MainMenuActionHandler.menuChangeAudioDelay(_:)))
        .keyBinding(mpv: "add", "audio-delay", "0.5", l10nKey: "menu.audio_delay_up")
      item("audio.audio_delay_plus_0_1s",
           #selector(MainMenuActionHandler.menuChangeAudioDelay(_:)))
        .alternate()
        .keyBinding(mpv: "add", "audio-delay", "0.1", l10nKey: "menu.audio_delay_up")
      item("audio.audio_delay_minus_0_5s",
           #selector(MainMenuActionHandler.menuChangeAudioDelay(_:)))
        .keyBinding(mpv: "add", "audio-delay", "-0.5", l10nKey: "menu.audio_delay_down")
      item("audio.audio_delay_minus_0_1s",
           #selector(MainMenuActionHandler.menuChangeAudioDelay(_:)))
        .alternate()
        .keyBinding(mpv: "add", "audio-delay", "-0.1", l10nKey: "menu.audio_delay_down")
      item("audio.reset_audio_delay",
           #selector(MainMenuActionHandler.menuResetAudioDelay(_:)))
        .keyBinding(mpv: "set", "audio-delay", "0", numeric: true)

      separator()

      menu("audio.audio_device")
        .onUpdate(mc.updateAudioDevice)

      separator()

      item("audio.audio_filters",
           #selector(AppDelegate.showAudioFilterWindow(_:)),
           keyEquivalent: "G",
           modifiers: [.shift, .command])
      menu("audio.saved_audio_filters")
        .rebuild(on: .savedAudioFilters) { mc.updateSavedFilters($0, type: MPVProperty.af) }
        .onUpdate { mc.updateSavedFilterStates($0, type: MPVProperty.af) }
    }
  }

  private func subtitlesMenu() -> MenuWrapper {
    menu("subtitles") {
      item("subtitles.show_subtitles_panel",
           #selector(MainWindowController.menuShowSubQuickSettings(_:)))
        .keyBinding(iina: .subPanel)
        .title { activePlayer.mainWindow.sidebars.isShowing(.settings, tab: .sub) ? Constants.String.hideSubtitlesPanel : Constants.String.subtitlesPanel }

      separator()

      item("subtitles.cycle_subtitles",
           #selector(MainMenuActionHandler.menuCycleTrack(_:)),
           tag: 2)
        .keyBinding(mpv: "cycle", "sub")
      menu("subtitles.subtitle")
        .onUpdate { mc.updateTracks(forMenu: $0, type: .sub) }
      item("subtitles.hide_subtitles",
           #selector(MainMenuActionHandler.menuToggleSubVisibility(_:)))
        .keyBinding(mpv: "cycle", "sub-visibility")
        .title { activePlayer.info.isSubVisible ? Constants.String.hideSubtitles : Constants.String.showSubtitles }
      menu("subtitles.secondary_subtitle")
        .onUpdate { mc.updateTracks(forMenu: $0, type: .secondSub) }
      item("subtitles.hide_secondary_subtitles",
           #selector(MainMenuActionHandler.menuToggleSecondSubVisibility(_:)))
        .keyBinding(mpv: "cycle", "secondary-sub-visibility")
        .title { activePlayer.info.isSecondSubVisible ? Constants.String.hideSecondSubtitles : Constants.String.showSecondSubtitles }
      item("subtitles.load_external_subtitle",
           #selector(MainMenuActionHandler.menuLoadExternalSub(_:)))

      separator()

      item("subtitles.find_online_subtitles",
           #selector(MainMenuActionHandler.menuFindOnlineSub(_:)))
        .keyBinding(iina: .findOnlineSubs)
        .title {
          let providerID = Preference.string(for: .onlineSubProvider) ?? OnlineSubtitle.Providers.openSub.id
          return String(format: Constants.String.findOnlineSubtitles, OnlineSubtitle.Providers.nameForID(providerID))
        }
      menu("subtitles.find_online_subtitles_from")
        .onUpdate(mc.updateOnlineSubSourceMenu)
      item("subtitles.save_downloaded_subtitle",
           #selector(MainMenuActionHandler.saveDownloadedSub(_:)))
        .keyBinding(iina: .saveDownloadedSub)

      separator()

      menu("subtitles.encoding") {
        // The first encoding is Auto, separated from the others.
        if let auto = AppData.encodings.first {
          item(verbatim: auto.title,
               #selector(MainMenuActionHandler.menuSetSubEncoding(_:)),
               object: auto.code)
          separator()
        }
        for encoding in AppData.encodings.dropFirst() {
          item(verbatim: encoding.title,
               #selector(MainMenuActionHandler.menuSetSubEncoding(_:)),
               object: encoding.code)
        }
      }
      .itemChecked { activePlayer.info.subEncoding == $0.representedObject as? String }

      separator()

      // Text size
      item("subtitles.scale_up",
           #selector(MainMenuActionHandler.menuChangeSubScale(_:)),
           tag: 5)
        .keyBinding(mpv: "multiply", "sub-scale", "1.1", range: 1.01...1.49)
      item("subtitles.scale_down",
           #selector(MainMenuActionHandler.menuChangeSubScale(_:)),
           tag: -5)
        .keyBinding(mpv: "multiply", "sub-scale", "0.9", range: 0.71...0.99)
      item("subtitles.reset_subtitle_scale",
           #selector(MainMenuActionHandler.menuChangeSubScale(_:)))
        .keyBinding(mpv: "set", "sub-scale", "1", numeric: true)

      separator()

      // Subtitle delay
      header { UIHelper.shared.localized("menu.sub_delay", activePlayer.info.subDelay.groupedStringUpTo6Decimals) }
      item("subtitles.subtitle_delay_plus_0_5s",
           #selector(MainMenuActionHandler.menuChangeSubDelay(_:)))
        .keyBinding(mpv: "add", "sub-delay", "0.5", l10nKey: "menu.sub_delay_up")
      item("subtitles.subtitle_delay_plus_0_1s",
           #selector(MainMenuActionHandler.menuChangeSubDelay(_:)))
        .alternate()
        .keyBinding(mpv: "add", "sub-delay", "0.1", l10nKey: "menu.sub_delay_up")
      item("subtitles.subtitle_delay_minus_0_5s",
           #selector(MainMenuActionHandler.menuChangeSubDelay(_:)))
        .keyBinding(mpv: "add", "sub-delay", "-0.5", l10nKey: "menu.sub_delay_down")
      item("subtitles.subtitle_delay_minus_0_1s",
           #selector(MainMenuActionHandler.menuChangeSubDelay(_:)))
        .alternate()
        .keyBinding(mpv: "add", "sub-delay", "-0.1", l10nKey: "menu.sub_delay_down")
      item("subtitles.reset_subtitle_delay",
           #selector(MainMenuActionHandler.menuResetSubDelay(_:)))
        .keyBinding(mpv: "set", "sub-delay", "0", numeric: true)

      separator()

      item("subtitles.font",
           #selector(MainMenuActionHandler.menuSubFont(_:)))
    }
  }

  private func pluginMenu() -> MenuWrapper {
    if IINA_ENABLE_PLUGIN_SYSTEM {
      // Plugins enable and disable their own items.
      return menu("plugin", use: mc.pluginMenu, autoenablesItems: false)
        .onUpdate { _ in
          activePlayer.events.emit(.menuUpdate)
          mc.updatePluginMenu()
        }
    } else {
      return menu("plugin", use: mc.pluginMenu)
        .hidden()
    }
  }

  private func windowMenu() -> MenuWrapper {
    menu("window", systemMenu: \.windowsMenu) {
      item("window.minimize",
           #selector(NSWindow.performMiniaturize(_:)),
           keyEquivalent: "m")
      item("window.zoom",
           #selector(NSWindow.performZoom(_:)))

      separator()
        .hidden()

      item("window.custom_touch_bar",
           #selector(NSApplication.toggleTouchBarCustomizationPalette(_:)))
        .hidden()

      separator()

      item("window.inspector",
           #selector(MainMenuActionHandler.menuShowInspector(_:)),
           keyEquivalent: "i")
      item("window.log_viewer",
           #selector(AppDelegate.showLogWindow(_:)),
           target: appDelegate,
           keyEquivalent: "l",
           modifiers: [.control, .command])

      separator()

      item("window.bring_all_to_front",
           #selector(NSApplication.arrangeInFront(_:)))
    }
  }

  // MARK: - Help

  private func helpMenu() -> MenuWrapper {
    menu("help", systemMenu: \.helpMenu) {
      item("help.iina_help",
           #selector(AppDelegate.helpAction(_:)),
           target: appDelegate,
           keyEquivalent: "?")
      item("help.dump_debug_info",
           #selector(AppDelegate.dumpDebugInfo(_:)),
           target: appDelegate,
           modifiers: .option)
        .alternate()

      separator()

      item("help.release_highlights",
           #selector(AppDelegate.showHighlights(_:)),
           target: appDelegate)

      separator()

      item("help.github",
           #selector(AppDelegate.githubAction(_:)),
           target: appDelegate)
      item("help.website",
           #selector(AppDelegate.websiteAction(_:)),
           target: appDelegate)
    }
  }

  // MARK: - Factories

  /// - Parameters:
  ///   - use: Populate into this menu instead of creating a new one.
  ///   - systemMenu: The `NSApplication` property to register the menu with (Services, Window, Help).
  ///   - autoenablesItems: Whether the menu automatically enables and disables its items.
  private func menu(_ titleKey: String,
                    use storedMenu: NSMenu? = nil,
                    systemMenu: ReferenceWritableKeyPath<NSApplication, NSMenu?>? = nil,
                    autoenablesItems: Bool = true,
                    @MenuItemsBuilder _ content: () -> [MenuItemWrapper] = { [] }) -> MenuWrapper {
    let menu = storedMenu ?? NSMenu()
    menu.title = ui.localized(titleKey)
    menu.autoenablesItems = autoenablesItems
    let wrapper = MenuWrapper(menu, controller: mc, items: content)
    if let systemMenu {
      // AppKit manages these menus; they don't need the wrapper as delegate.
      NSApp[keyPath: systemMenu] = menu
    } else {
      menu.delegate = wrapper
    }
    return wrapper
  }

  private func item(_ titleKey: String, _ action: Selector? = nil, target: AnyObject? = nil,
                    keyEquivalent: String = "", modifiers: NSEvent.ModifierFlags = .command,
                    tag: Int = 0) -> MenuItemWrapper {
    let item = NSMenuItem(title: ui.localized(titleKey), action: action, keyEquivalent: keyEquivalent)
    item.keyEquivalentModifierMask = modifiers
    item.target = target
    item.tag = tag
    return MenuItemWrapper(item)
  }

  /// For items with verbatim titles and a `representedObject`.
  private func item(verbatim title: String, _ action: Selector?, object: Any?) -> MenuItemWrapper {
    let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
    item.representedObject = object
    return MenuItemWrapper(item)
  }

  private func separator() -> MenuItemWrapper { MenuItemWrapper(.separator()) }

  private func header(_ makeTitle: @escaping @MainActor () -> String) -> MenuItemWrapper {
    let item: NSMenuItem
    if #available(macOS 14.0, *) {
      item = .sectionHeader(title: "")
    } else {
      item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
      item.isEnabled = false
    }
    return MenuItemWrapper(item).title(makeTitle)
  }
}

// MARK: - Menu wrappers

fileprivate final class MenuItemWrapper {
  let item: NSMenuItem
  let submenu: MenuWrapper?

  private(set) var keyBinding: MenuKeyBinding?
  /// Functions that update the item before its menu opens.
  private var updates: [@MainActor (NSMenuItem) -> Void] = []

  init(_ item: NSMenuItem, submenu: MenuWrapper? = nil) {
    self.item = item
    self.submenu = submenu
  }

  @MainActor func update() {
    for update in updates {
      update(item)
    }
  }
}

final class MenuWrapper: NSObject, NSMenuDelegate {
  let menu: NSMenu
  private let itemWrappers: [MenuItemWrapper]

  /// The corresponding menu item in its parent menu.
  fileprivate private(set) lazy var item: NSMenuItem = {
    let item = NSMenuItem(title: self.menu.title, action: nil, keyEquivalent: "")
    item.submenu = self.menu
    return item
  }()

  private var updateHandler: (@MainActor (NSMenu) -> Void)?
  private var itemCheckHandler: (@MainActor (NSMenuItem) -> Bool)?
  private var preferenceObserver: Preference.Observer?

  private unowned let controller: MenuController

  fileprivate init(_ menu: NSMenu, controller: MenuController, @MenuItemsBuilder items: () -> [MenuItemWrapper]) {
    self.menu = menu
    self.controller = controller
    self.itemWrappers = items()
    super.init()
    self.itemWrappers.forEach { menu.addItem($0.item) }
  }

  /// All items in this menu and its submenus that declare a key binding, in menu order.
  func keyBindableMenuItems() -> [(NSMenuItem, MenuKeyBinding)] {
    var result: [(NSMenuItem, MenuKeyBinding)] = []
    for child in itemWrappers {
      if let binding = child.keyBinding {
        result.append((child.item, binding))
      }
      if let submenu = child.submenu {
        result += submenu.keyBindableMenuItems()
      }
    }
    return result
  }

  /// Updates the menu when needed.
  ///
  /// It does these in the following order:
  ///   1. `onOpen` is called to rebuild the menu.
  ///   2. The declared items call their update functions in `updates`.
  ///   3. `isItemChecked` is called to add tick mark to the correct items.
  ///   All of these functions are optional.
  func menuNeedsUpdate(_ menu: NSMenu) {
    // AppKit also calls this before searching the menu for a key equivalent, since we don't implement
    // `menuHasKeyEquivalent(_:for:target:action:)`. Don't need to rebuild the menu in this case.
    // The items with dynamic shortcuts (e.g. saved filter and plugin items) are kept up to date separately.
    guard !controller.isDisabled, menu.propertiesToUpdate.contains(.propertyItemTitle) else { return }
    updateHandler?(menu)
    for item in itemWrappers {
      item.update()
    }
    if let itemCheckHandler {
      for item in menu.items {
        item.state = itemCheckHandler(item) ? .on : .off
      }
    }
  }
}

// MARK: - Result builder and modifiers

@resultBuilder
fileprivate enum MenuItemsBuilder {
  static func buildExpression(_ item: MenuItemWrapper) -> [MenuItemWrapper] { [item] }
  static func buildExpression(_ menu: MenuWrapper) -> [MenuItemWrapper] { [MenuItemWrapper(menu.item, submenu: menu)] }
  static func buildBlock(_ components: [MenuItemWrapper]...) -> [MenuItemWrapper] { components.flatMap { $0 } }
  static func buildOptional(_ component: [MenuItemWrapper]?) -> [MenuItemWrapper] { component ?? [] }
  static func buildEither(first component: [MenuItemWrapper]) -> [MenuItemWrapper] { component }
  static func buildEither(second component: [MenuItemWrapper]) -> [MenuItemWrapper] { component }
  static func buildArray(_ components: [[MenuItemWrapper]]) -> [MenuItemWrapper] { components.flatMap { $0 } }
  static func buildLimitedAvailability(_ component: [MenuItemWrapper]) -> [MenuItemWrapper] { component }
}


fileprivate extension MenuWrapper {
  func recentDocumentsMenu() -> Self {
    let setMenuName = NSSelectorFromString("_setMenuName:")
    if menu.responds(to: setMenuName) {
      menu.perform(setMenuName, with: "NSRecentDocumentsMenu")
    }
    return self
  }

  func onUpdate(_ update: @escaping @MainActor (NSMenu) -> Void) -> Self {
    updateHandler = update
    return self
  }

  func itemChecked(_ isChecked: @escaping @MainActor (NSMenuItem) -> Bool) -> Self {
    itemCheckHandler = isChecked
    return self
  }

  /// Rebuild the menu if a preference key changed.
  func rebuild(on key: Preference.Key, _ rebuild: @escaping @MainActor (NSMenu) -> Void) -> Self {
    let menu = self.menu
    let observer = Preference.Observer()
    observer.add(key, runNow: true) { _ in
      MainActor.assumeIsolated { rebuild(menu) }
    }
    preferenceObserver = observer
    return self
  }

  /// Hide itself from the parent menu.
  func hidden(_ isHidden: Bool = true) -> Self {
    item.isHidden = isHidden
    return self
  }
}

fileprivate extension MenuItemWrapper {
  func hidden(_ isHidden: Bool = true) -> Self {
    item.isHidden = isHidden
    return self
  }

  func alternate() -> Self {
    item.isAlternate = true
    return self
  }

  func onUpdate(_ update: @escaping @MainActor (NSMenuItem) -> Void) -> Self {
    updates.append(update)
    return self
  }

  func title(_ makeTitle: @escaping @MainActor () -> String) -> Self {
    onUpdate { $0.title = makeTitle() }
  }

  func checked(_ condition: @escaping @MainActor () -> Bool) -> Self {
    onUpdate { $0.state = condition() ? .on : .off }
  }

  func keyBinding(iina command: IINACommand) -> Self {
    keyBinding = MenuKeyBinding(isIINACommand: true, action: [command.rawValue],
                                normalizeLastNum: false, numRange: nil, l10nKey: nil)
    return self
  }

  /// Takes this item's key equivalent from the key binding for an mpv command.
  /// - Parameters:
  ///   - command: The command and its arguments, e.g. `"add", "volume", "5"`.
  ///   - numeric: Whether the last argument is compared as a number (`"1"` matches `"1.0"`). Can be implied by `range` and `l10nKey`.
  ///   - range: A key binding whose last argument is in this range also matches; the item then uses that value.
  ///   - l10nKey: Localization key of a format string for the title, filled in with the matched value.
  func keyBinding(mpv command: String..., numeric: Bool = false, range: ClosedRange<Double>? = nil,
                  l10nKey: String? = nil) -> Self {
    keyBinding = MenuKeyBinding(isIINACommand: false, action: command,
                                normalizeLastNum: numeric || range != nil || l10nKey != nil,
                                numRange: range, l10nKey: l10nKey)
    return self
  }
}
