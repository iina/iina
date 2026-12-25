//
//  MainWindowMenuActions.swift
//  iina
//
//  Created by lhc on 13/8/2017.
//  Copyright © 2017 lhc. All rights reserved.
//

import Cocoa

extension MainWindowController {

  @objc func menuShowPlaylistPanel(_ sender: NSMenuItem) {
    handleIINACommand(.playlistPanel)
  }

  @objc func menuShowChaptersPanel(_ sender: NSMenuItem) {
    handleIINACommand(.chapterPanel)
  }

  @objc func menuShowVideoQuickSettings(_ sender: NSMenuItem) {
    handleIINACommand(.videoPanel)
  }

  @objc func menuShowAudioQuickSettings(_ sender: NSMenuItem) {
    handleIINACommand(.audioPanel)
  }

  @objc func menuShowSubQuickSettings(_ sender: NSMenuItem) {
    handleIINACommand(.subPanel)
  }

  @objc func menuChangeWindowSize(_ sender: NSMenuItem) {
    // -1: normal(non-retina), same as 1 when on non-retina screen
    //  0: half
    //  1: normal
    //  2: double
    //  3: fit screen
    //  10: smaller size
    //  11: bigger size
    switch sender.tag {
    case 0, 1, 2:
      setWindowScale([0.5, 1, 2][sender.tag])
    case 3:
      fitWindowToScreen()
    case 10, 11:
      stepWindowSize(bigger: sender.tag == 11)
    default:
      return
    }
  }

  func fitWindowToScreen() {
    guard let window, !fsState.isFullscreen else { return }
    let screenFrame = (window.screen ?? NSScreen.main!).visibleFrame
    window.center()
    let newFrame = window.frame.centeredResize(to: window.frame.size.shrink(toSize: screenFrame.size))
    window.setFrame(newFrame, display: true, animate: true)
  }

  func stepWindowSize(bigger: Bool) {
    guard let window, !fsState.isFullscreen else { return }
    let newWidth = window.frame.width + (bigger ? 25 : -25)
    let newHeight = newWidth / currentWindowAspectRatio.aspect
    let newSize = NSSize(width: newWidth, height: newHeight).satisfyMinSizeWithSameAspectRatio(window.minSize)
    let newFrame = window.frame.centeredResize(to: newSize)
    window.setFrame(newFrame, display: true, animate: true)
  }

  @objc func menuAlwaysOnTop(_ sender: AnyObject) {
    setWindowFloatingOnTop(!isOntop)
  }

  @objc func menuLockAspectRatio(_ sender: NSMenuItem) {
    let unlock = Preference.bool(for: .unlockWindowAspectRatio)
    Preference.set(!unlock, for: .unlockWindowAspectRatio)
  }

  @objc func menuTogglePIP(_ sender: NSMenuItem) {
    togglePIP()
  }

  @objc func menuToggleFullScreen(_ sender: NSMenuItem) {
    toggleWindowFullScreen()
  }

  @objc func menuSwitchToMiniPlayer(_ sender: NSMenuItem) {
    player.switchToMiniPlayer()
  }

  @objc func menuSetDelogo(_ sender: NSMenuItem) {
    if sender.state == .on {
      if let filter = player.info.delogoFilter {
        let _ = player.removeVideoFilter(filter)
        player.info.delogoFilter = nil
      }
    } else {
      self.sidebars.hideAllSideBars {
        self.interactiveMode.enter(mode: .delogo)
      }
    }
  }
}
