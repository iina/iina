//
//  SimpleTime.swift
//  iina
//
//  Created by lhc on 25/7/16.
//  Copyright © 2016 lhc. All rights reserved.
//

import Foundation

class VideoTime {
  static let infinite = VideoTime(999, 0, 0)
  static let zero = VideoTime(0)

  var second: Double

  var stringRepresentation: String {
    stringRepresentationWithPrecision(0)
  }

  /// Return this time as a string with the given precision.
  ///
  /// The value of the `precision` parameter controls the number of fractional digits in the seconds portion of the returned time
  /// string and is interpreted as follows:
  /// | Value | Precision |
  /// | --- | --- |
  /// | 0 | 1 second  |
  /// | 1 | 100 milliseconds |
  /// | 2 | 10 milliseconds |
  /// | 3 | 1 millisecond |
  /// - Important: The time is also displayed in the macOS
  ///     [Control Center](https://support.apple.com/guide/mac-help/quickly-change-settings-mchl50f94f8f/mac)
  ///     Now Playing module. Now Playing uses 1 second precision. When the IINA OSC is also configured to use 1 second precision
  ///     it is important that the times displayed match. This means IINA **must** use the same rounding method that Now Playing
  ///     uses, [rounding half down](https://en.wikipedia.org/wiki/Rounding#Rounding_half_down).  IINA must
  ///     round 0.5 to 0 and 0.51 to 1.
  /// - Parameter precision: Precision to use for the seconds portion of the returned string.
  /// - Returns: A string containing the time in the format "hh:mm:ss.sss", with the number of digits in the fraction controlled by the
  ///     precision parameter.
  func stringRepresentationWithPrecision(_ precision: UInt) -> String {
    if self == Constants.Time.infinite {
      return "End"
    }

    // libmpv reports NaN/±Inf for `duration`/`time-pos` on live or un-seekable streams.
    // `Int(_: Double)` traps on non-finite input, so sanitize to 0 before any conversion
    // below. This runs on the main-thread UI timer, so a trap here crashes the app.
    let second = self.second.isFinite ? self.second : 0

    // Whether to include fractional seconds.
    let precise = precision >= 1 && precision <= 3

    // When rounding to seconds IINA must do so by rounding half down in order to match up with the
    // time displayed in the Control Center Now Playing module. At this time the Swift rounded
    // method does not support such a rounding rule.
    let rounded = precise ? Int(second) : Int(second.roundedHalfDown())

    let h = rounded / 3600
    let remaining = rounded % 3600
    let m = remaining / 60

    let h_ = h > 0 ? "\(h):" : ""
    let m_ = m < 10 ? "0\(m)" : "\(m)"
    let s_: String
    if precise {
      let secondsField = String(format: "%0\(precision + 3).\(precision)f", fmod(second, 60))
      if secondsField.hasPrefix("60") {
        let carried = rounded + 60
        let ch = carried / 3600, crem = carried % 3600, cm = crem / 60
        let ch_ = ch > 0 ? "\(ch):" : ""
        let cm_ = cm < 10 ? "0\(cm)" : "\(cm)"
        return ch_ + cm_ + ":" + String(format: "%0\(precision + 3).\(precision)f", 0.0)
      }
      s_ = secondsField
    } else {
      let s = remaining % 60
      s_ = s < 10 ? "0\(s)" : "\(s)"
    }

    return h_ + m_ + ":" + s_
  }

  convenience init?(_ format: String) {
    let split = Array(format.split(separator: ":").reversed())

    let hour: Int? = split.count > 2 ? Int(split[2]) : nil
    let minute: Int? = split.count > 1 ? Int(split[1]) : nil
    let second: Double? = !split.isEmpty ? Double(split[0]) : nil

    if hour == nil && minute == nil && second == nil {
      return nil
    }

    self.init(hour ?? 0, minute ?? 0, second ?? 0.0)
  }

  init(_ second: Double) {
    self.second = second

  }

  init(_ hour: Int, _ minute: Int, _ second: Double) {
    self.second = Double(hour * 3600 + minute * 60) + second
  }

  /** whether self in [min, max) */
  func between(_ min: VideoTime, _ max: VideoTime) -> Bool {
    return self >= min && self < max
  }

}

extension VideoTime: Comparable { }

fileprivate extension VideoTime {
  /// `second` sanitized to a finite value. libmpv can report NaN/±Inf for live or
  /// un-seekable streams, and `Int(_: Double)` traps on non-finite input.
  var finiteSecond: Double { second.isFinite ? second : 0 }
}

func <(lhs: VideoTime, rhs: VideoTime) -> Bool {
  // ignore additional digits and compare the time in milliseconds
  return Int(lhs.finiteSecond * 1000) < Int(rhs.finiteSecond * 1000)
}

func ==(lhs: VideoTime, rhs: VideoTime) -> Bool {
  // ignore additional digits and compare the time in milliseconds
  return Int(lhs.finiteSecond * 1000) == Int(rhs.finiteSecond * 1000)
}

func *(lhs: VideoTime, rhs: Double) -> VideoTime {
  return VideoTime(lhs.second * rhs)
}

func /(lhs: VideoTime?, rhs: VideoTime?) -> Double? {
  if let lhs, let rhs {
    // A zero (or non-finite) duration would yield ±Inf/NaN, which surfaces as a broken seek bar /
    // progress value (grill F31). Return nil so callers fall back to their own default.
    guard rhs.second != 0, rhs.second.isFinite else { return nil }
    return lhs.second / rhs.second
  } else {
    return nil
  }
}

func -(lhs: VideoTime, rhs: VideoTime) -> VideoTime {
  return VideoTime(lhs.second - rhs.second)
}
