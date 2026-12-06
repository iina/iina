//
//  OSDMessage.swift
//  iina
//
//  Created by lhc on 27/7/16.
//  Copyright © 2016 lhc. All rights reserved.
//

/// Available constants in OSD messages:
///
/// {{duration}}
/// {{preciseDuration}}
/// {{position}}
/// {{precisePosition}}
/// {{percentPos}}
/// {{currChapter}}
/// {{chapterCount}}

import Foundation


fileprivate func toPercent(_ value: Double, _ bound: Double) -> Double {
  return (value + bound).clamped(to: 0...(bound * 2)) / (bound * 2)
}


fileprivate func makeAttributedString(
  part1: String,
  fontSize part1FontSize: CGFloat,
  isSecondary part1IsSecondary: Bool,
  part2: String,
  fontSize part2FontSize: CGFloat,
  isSecondary part2IsSecondary: Bool,
) -> NSAttributedString? {
  let attrString = NSMutableAttributedString()
  attrString.append(NSAttributedString(string: part1, attributes: [
    .font: NSFont.monospacedDigitSystemFont(ofSize: part1FontSize, weight: .regular),
    .foregroundColor: part1IsSecondary ? NSColor.secondaryLabelColor : NSColor.labelColor,
  ]))
  attrString.append(NSAttributedString(string: part2, attributes: [
    .font: NSFont.monospacedDigitSystemFont(ofSize: part2FontSize, weight: .regular),
    .foregroundColor: part2IsSecondary ? NSColor.secondaryLabelColor : NSColor.labelColor,
  ]))
  return attrString
}


fileprivate func defaultAttributedString(_ string: String, separator: Character, fontSize: CGFloat, smallFontSize: CGFloat) -> NSAttributedString? {
  let parts = string.split(separator: separator, maxSplits: 1)
  if parts.count == 2 {
    return makeAttributedString(
      part1: String(parts[0]), fontSize: smallFontSize, isSecondary: true,
      part2: String(parts[1]), fontSize: fontSize, isSecondary: false,
    )
  }
  return nil
}


enum OSDType {
  case normal
  case withText(String)
  case withProgress(Double)
  case withPosition(Double)
  case withLeftToRightText(String)
}

enum OSDMessage {

  case fileStart(String)

  case pause
  case resume
  case seek(String, String, Double)  // current, total, percentage
  case showTime(Double) // percentage
  case volume(Double)
  case speed(Double)
  case aspect(String)
  case crop(String)
  case rotate(Int)
  case deinterlace(Bool)
  case hwdec(Bool)
  case audioDelay(Double)
  case subDelay(Double)
  case subScale(Double)
  case subHidden
  case subVisible
  case secondSubDelay(Double)
  case secondSubScale(Double)
  case secondSubHidden
  case secondSubPos(Double)
  case secondSubVisible
  case subPos(Double)
  case mute
  case unMute
  case screenshot
  case abLoop(PlaybackInfo.LoopStatus)
  case abLoopUpdate(PlaybackInfo.LoopStatus, String)
  case stop
  case chapter(String)
  case track(MPVTrack)
  case addToPlaylist(Int)
  case clearPlaylist
  case subReloaded(String)

  case contrast(Int)
  case hue(Int)
  case saturation(Int)
  case brightness(Int)
  case gamma(Int)

  case addFilter(String)
  case removeFilter

  case startFindingSub(String)  // sub source
  case foundSub(Int)
  case downloadingSub(Int, String)  // download count, sub source
  case downloadedSub(String)  // filename
  case savedSub
  case cannotLogin
  case fileError
  case networkError
  case canceled
  case cannotConnect
  case timedOut
  case onlineSubQuotaExceeded(String?)

  case fileLoop
  case playlistLoop
  case noLoop

  case custom(String)
  case customWithDetail(String, String)

  /// `True` if this OSD message has been suppressed by the user, otherwise `false`.
  ///
  /// Through settings on the `UI` tab a user can choose to not have certain OSD messages shown. This is useful in certain
  /// applications such as looping in a kiosk or scrubbing through a video without distractions.
  var isDisabled: Bool {
    switch self {
    case .fileStart: return Preference.bool(for: .disableOSDFileStartMsg)
    case .pause: return Preference.bool(for: .disableOSDPauseResumeMsgs)
    case .resume: return Preference.bool(for: .disableOSDPauseResumeMsgs)
    case .seek: return Preference.bool(for: .disableOSDSeekMsg)
    case .speed: return Preference.bool(for: .disableOSDSpeedMsg)
    default: return false
    }
  }

  /// `True` if this message must always be shown, otherwise `false`.
  ///
  /// A user may disable the OSD by unchecking the `Enable OSD` setting found on the `UI` tab in the `On Screen Display`
  /// section of IINA's settings. Or they may check the `Use mpv's OSD` setting found on the `Advanced` tab which implicitly
  /// disables IINA's OSD. _However_ not all OSD messages are optional notifications. The `Find Online Subtitles` feature
  /// uses the OSD for its user interface. These messages must still be displayed when the OSD is disabled.
  var alwaysEnabled: Bool {
    switch self {
    case .canceled: fallthrough
    case .cannotConnect: fallthrough
    case .cannotLogin: fallthrough
    case .downloadedSub: fallthrough
    case .fileError: fallthrough
    case .foundSub: fallthrough
    case .networkError: fallthrough
    case .onlineSubQuotaExceeded: fallthrough
    case .savedSub: fallthrough
    case .startFindingSub: fallthrough
    case .timedOut:
      return true
    default: return false
    }
  }

  func titleAndType() -> (String, OSDType) {
    switch self {
    case .fileStart(let filename):
      return (filename, .normal)

    case .pause:
      return (NSLocalizedString("osd.pause", comment: "Pause"),
              .withLeftToRightText("{{position}} / {{duration}}"))

    case .resume:
      return (NSLocalizedString("osd.resume", comment: "Resume"),
              .withLeftToRightText("{{position}} / {{duration}}"))

    case .seek(let current, let total, let percent):
      return (current + " / " + total, .withPosition(percent))

    case .showTime(let percent):
      return ("{{precisePosition}} / {{preciseDuration}}", .withPosition(percent))

    case .volume(let value):
      let text = String(format: NSLocalizedString("osd.volume", comment: "Volume: %@"), String(format: "%.0f", value))
      return (text, .withProgress(value / Preference.double(for: .maxVolume)))

    case .speed(let value):
      return (
        String(format: NSLocalizedString("osd.speed", comment: "Speed: %@x"), value.groupedStringUpTo6Decimals),
        .normal
      )

    case .aspect(var value):
      if value == "Default" {
        value = Constants.String.default
      }
      return (
        String(format: NSLocalizedString("osd.aspect", comment: "Aspect Ratio: %@"), value),
        .normal
      )

    case .crop(var value):
      if value == "None" {
        value = Constants.String.none
      }
      return (
        String(format: NSLocalizedString("osd.crop", comment: "Crop: %@"), value),
        .normal
      )

    case .rotate(let value):
      return (
        String(format: NSLocalizedString("osd.rotate", comment: "Rotate: %i°"), value),
        .normal
      )

    case .deinterlace(let enabled):
      return (
        String(format: NSLocalizedString("osd.deinterlace", comment: "Deinterlace: %@"), enabled ? NSLocalizedString("general.on", comment: "On") : NSLocalizedString("general.off", comment: "Off")),
        .normal
      )

    case .hwdec(let enabled):
      return (
        String(format: NSLocalizedString("osd.hwdec", comment: "Hardware Decoding: %@"), enabled ? NSLocalizedString("general.on", comment: "On") : NSLocalizedString("general.off", comment: "Off")),
        .normal
      )

    case .audioDelay(let value):
      if value == 0 {
        return (
          NSLocalizedString("osd.audio_delay.nodelay", comment: "Audio Delay: No Delay"),
          .withProgress(0.5)
        )
      } else {
        let valueStr = abs(value).groupedStringUpTo6Decimals
        let text: String
        if value > 0 {
          text = String(format: NSLocalizedString("osd.audio_delay.later", comment: "Audio Delay: %@s Later"), valueStr)
        } else {
          text = String(format: NSLocalizedString("osd.audio_delay.earlier", comment: "Audio Delay: %@s Earlier"), valueStr)
        }
        return (text, .withProgress(toPercent(value, 10)))
      }

    case .secondSubDelay(let value):
      if value == 0 {
        return (
          NSLocalizedString("osd.sub_second_delay.nodelay", comment: "Secondary Subtitle Delay: No Delay"),
          .withProgress(0.5)
        )
      } else {
        let valueStr = abs(value).groupedStringUpTo6Decimals
        let text: String
        if value > 0 {
          text = String(format: NSLocalizedString("osd.sub_second_delay.later", comment: "Secondary Subtitle Delay: %@s Later"), valueStr)
        } else {
          text = String(format: NSLocalizedString("osd.sub_second_delay.earlier", comment: "Secondary Subtitle Delay: %@s Earlier"), valueStr)
        }
        return (text, .withProgress(toPercent(value, 10)))
      }

    case .secondSubPos(let value):
      let text = String(format: NSLocalizedString("osd.sub_second_pos", comment: "Secondary Subtitle Position: %@"), value.groupedStringUpTo6Decimals)
      return (text, .withProgress(value / 100))

    case .secondSubScale(let value):
      let text = String(format: NSLocalizedString("osd.sub_second_scale", comment: "Secondary Subtitle Scale: %@x"), value.groupedStringUpTo6Decimals)
      return (text, .normal)

    case .subDelay(let value):
      if value == 0 {
        return (
          NSLocalizedString("osd.sub_delay.nodelay", comment: "Subtitle Delay: No Delay"),
          .withProgress(0.5)
        )
      } else {
        let valueStr = abs(value).groupedStringUpTo6Decimals
        let text: String
        if value > 0 {
          text = String(format: NSLocalizedString("osd.sub_delay.later", comment: "Subtitle Delay: %@s Later"), valueStr)
        } else {
          text = String(format: NSLocalizedString("osd.sub_delay.earlier", comment: "Subtitle Delay: %@s Earlier"), valueStr)
        }
        return (text, .withProgress(toPercent(value, 10)))
      }

    case .subPos(let value):
      let text = String(format: NSLocalizedString("osd.subtitle_pos", comment: "Subtitle Position: %@"), value.groupedStringUpTo6Decimals)
      return (text, .withProgress(value / 100))

    case .subHidden:
      return (NSLocalizedString("osd.sub_hidden", comment: "Subtitles Hidden"), .normal)

    case .subVisible:
      return (NSLocalizedString("osd.sub_visible", comment: "Subtitles Visible"), .normal)

    case .secondSubHidden:
      return (NSLocalizedString("osd.sub_second_hidden", comment: "Second Subtitles Hidden"), .normal)

    case .secondSubVisible:
      return (NSLocalizedString("osd.sub_second_visible", comment: "Second Subtitles Visible"), .normal)

    case .mute:
      return (NSLocalizedString("osd.mute", comment: "Mute"), .normal)

    case .unMute:
      return (NSLocalizedString("osd.unmute", comment: "Unmute"), .normal)

    case .screenshot:
      return (NSLocalizedString("osd.screenshot", comment: "Screenshot Captured"), .normal)

    case .abLoop(let value):
      // The A-B loop command was invoked.
      switch (value) {
      case .cleared:
        return (NSLocalizedString("osd.abloop.clear", comment: "AB-Loop: Cleared"), .normal)
      case .aSet:
        return (NSLocalizedString("osd.abloop.a", comment: "AB-Loop: A"),
                .withLeftToRightText("{{position}} / {{duration}}"))
      case .bSet:
        return (NSLocalizedString("osd.abloop.b", comment: "AB-Loop: B"),
                .withLeftToRightText("{{position}} / {{duration}}"))
      }

    case .abLoopUpdate(let value, let position):
      // One of the A-B loop points has been updated to the given position.
      switch (value) {
      case .cleared:
        Logger.fatal("Attempt to display invalid OSD message, type: .abLoopUpdate value: .cleared position \(position)")
      case .aSet:
        return (NSLocalizedString("osd.abloop.a", comment: "AB-Loop: A"),
                .withLeftToRightText("\(position) / {{duration}}"))
      case .bSet:
        return (NSLocalizedString("osd.abloop.b", comment: "AB-Loop: B"),
                .withLeftToRightText("\(position) / {{duration}}"))
      }

    case .stop:
      return (NSLocalizedString("osd.stop", comment: "Stop"), .normal)

    case .chapter(let name):
      return (
        String(format: NSLocalizedString("osd.chapter", comment: "Chapter: %@"), name),
        .withLeftToRightText("({{currChapter}}/{{chapterCount}}) {{position}} / {{duration}}")
      )

    case .track(let track):
      let keySuffix: String
      switch track.type {
      case .video: keySuffix = "video"
      case .audio: keySuffix = "audio"
      case .sub: keySuffix = "sub"
      case .secondSub:
        // This enum constant is only used for setting the secondary subtitle. No track should use
        // this type. This is an internal error.
        Logger.log("Invalid subtitle track type: secondSub", level: .error)
        keySuffix = "sub"
      }
      let trackTypeStr = String(format: NSLocalizedString("track." + keySuffix,
        comment: "Kind of track (Audio, Video, Subtitle)"))
      return (trackTypeStr + ": " + track.readableTitle, .normal)

    case .subScale(let value):
      let text = String(format: NSLocalizedString("osd.subtitle_scale", comment: "Subtitle Scale: %@x"), value.groupedStringUpTo6Decimals)
      return (text, .normal)

    case .addToPlaylist(let count):
      return (
        String(format: NSLocalizedString("osd.add_to_playlist", comment: "Added %i Files to Playlist"), count),
        .normal
      )

    case .clearPlaylist:
      return (NSLocalizedString("osd.clear_playlist", comment: "Cleared Playlist"), .normal)

    case .subReloaded(let fileName):
      return (
        String(format: NSLocalizedString("osd.sub_reloaded", comment: "Subtitle Reloaded: %@"), fileName),
        .normal
      )

    case .contrast(let value):
      return (
        String(format: NSLocalizedString("osd.video_eq.contrast", comment: "Contrast: %i"), value),
        .withProgress(toPercent(Double(value), 100))
      )

    case .gamma(let value):
      return (
        String(format: NSLocalizedString("osd.video_eq.gamma", comment: "Grama: %i"), value),
        .withProgress(toPercent(Double(value), 100))
      )

    case .hue(let value):
      return (
        String(format: NSLocalizedString("osd.video_eq.hue", comment: "Hue: %i"), value),
        .withProgress(toPercent(Double(value), 100))
      )

    case .saturation(let value):
      return (
        String(format: NSLocalizedString("osd.video_eq.saturation", comment: "Saturation: %i"), value),
        .withProgress(toPercent(Double(value), 100))
      )

    case .brightness(let value):
      return (
        String(format: NSLocalizedString("osd.video_eq.brightness", comment: "Brightness: %i"), value),
        .withProgress(toPercent(Double(value), 100))
      )

    case .addFilter(let name):
      return (
        String(format: NSLocalizedString("osd.filter_added", comment: "Added Filter: %@"), name),
        .normal
      )

    case .removeFilter:
      return (
        NSLocalizedString("osd.filter_removed", comment: "Removed Filter"),
        .normal
      )

    case .startFindingSub(let source):
      return (
        NSLocalizedString("osd.find_online_sub", comment: "Finding online subtitles..."),
        .withText(NSLocalizedString("osd.find_online_sub.source", comment: "from") + " " + source)
      )

    case .foundSub(let count):
      let str = count == 0 ?
        NSLocalizedString("osd.sub_not_found", comment: "No subtitles found.") :
        String(format: NSLocalizedString("osd.sub_found", comment: "%d subtitle(s) found."), count)
      return (str, .normal)

    case .downloadingSub(let count, let source):
      let str = String(format: NSLocalizedString("osd.sub_downloading", comment: "Downloading %d subtitles"), count)
      return (str, .withText(NSLocalizedString("osd.find_online_sub.source", comment: "from") + " " + source))

    case .downloadedSub(let filename):
      return (
        NSLocalizedString("osd.sub_downloaded", comment: "Subtitle downloaded"),
        .withText(filename)
      )

    case .savedSub:
      return (
        NSLocalizedString("osd.sub_saved", comment: "Subtitle saved"),
        .normal
      )

    case .networkError:
      return (
        NSLocalizedString("osd.network_error", comment: "Network error"),
        .normal
      )

    case .fileError:
      return (
        NSLocalizedString("osd.file_error", comment: "Error reading file"),
        .normal
      )

    case .cannotLogin:
      return (
        NSLocalizedString("osd.cannot_login", comment: "Cannot login"),
        .normal
      )

    case .canceled:
      return (
        NSLocalizedString("osd.canceled", comment: "Canceled"),
        .normal
      )

    case .cannotConnect:
      return (
        NSLocalizedString("osd.cannot_connect", comment: "Cannot connect"),
        .normal
      )

    case .timedOut:
      return (
        NSLocalizedString("osd.timed_out", comment: "Timed out"),
        .normal
      )

    case .onlineSubQuotaExceeded(let resetTime):
      let detail: String
      if let resetTime, !resetTime.isEmpty {
        detail = String(format: NSLocalizedString("osd.sub_quota_exceeded.detail", comment: "Try again after %@"), resetTime)
      } else {
        detail = NSLocalizedString("osd.sub_quota_exceeded.detail_unknown", comment: "Try again later")
      }
      return (
        NSLocalizedString("osd.sub_quota_exceeded", comment: "Subtitle download limit reached"),
        .withText(detail)
      )

    case .fileLoop:
      return (
        NSLocalizedString("osd.file_loop", comment: "Enable file looping"),
          .normal
      )

    case .playlistLoop:
      return (
        NSLocalizedString("osd.playlist_loop", comment: "Enable playlist looping"), 
          .normal
      )

    case .noLoop:
      return (
        NSLocalizedString("osd.no_loop", comment: "Disable loop"),
          .normal
      )

    case .custom(let message):
      return (message, .normal)

    case .customWithDetail(let message, let detail):
      return (message, .withText(detail))
    }
  }

  func attributedTitle(_ label: String, fontSize: CGFloat, smallFontSize: CGFloat) -> NSAttributedString? {
    switch self {
    case .seek(let current, let total, _):
      return makeAttributedString(
        part1: current, fontSize: fontSize, isSecondary: false,
        part2: " / " + total, fontSize: smallFontSize, isSecondary: true
      )
    case .volume, .speed, .aspect, .crop, .rotate, .deinterlace,
        .audioDelay, .subPos, .subDelay, .secondSubPos, .secondSubDelay,
        .brightness, .contrast, .saturation, .gamma, .hue,
        .track, .chapter,
        .hwdec, .abLoop, .abLoopUpdate:
      return defaultAttributedString(label, separator: ":", fontSize: fontSize, smallFontSize: smallFontSize)
    default:
      return nil
    }
  }

  func image() -> NSImage? {
    // icons don't look great in OSDs
    return nil

//    switch self {
//    case .volume(let val):
//      let intVal = (Int(val / 30) + 1).clamped(to: 1...3)
//      return .sf("speaker.wave.\(intVal).fill")
//    case .mute: return .sf("speaker.slash.fill")
//    case .unMute: return .sf("speaker.fill")
//    case .speed: return .sf("chevron.forward.dotted.chevron.forward")
//    case .pause: return .sf("pause.fill")
//    case .resume: return .sf("play.fill")
//    case .stop: return .sf("stop.fill")
//    case .abLoop, .abLoopUpdate: return .sf("arrow.2.squarepath")
//    case .playlistLoop: return .sf("repeat")
//    case .fileLoop: return .sf("repeat.1")
//    case .noLoop: return .sf("repeat.badge.xmark", "repeat.badge.xmark.circle.fill")
//    case .audioDelay, .subDelay, .secondSubDelay:
//      return .sf("clock.arrow.trianglehead.counterclockwise.rotate.90")
//    default:
//      return nil
//    }
  }
}
