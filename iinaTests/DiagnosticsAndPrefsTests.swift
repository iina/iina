//
//  DiagnosticsAndPrefsTests.swift
//  iinaTests
//
//  F20: warning/error messages must always be captured into the in-memory diagnostic ring buffer,
//  even when file logging is disabled (the default), so field failures leave a trail.
//  F27: critical numeric preferences must be validated at startup — an out-of-range / forward-version
//  value is reported and clamped, not silently coerced.
//

import XCTest
@testable import IINA

final class DiagnosticsRingBufferTests: XCTestCase {

  // MARK: - F20: always-on diagnostic capture

  func testErrorIsCapturedInDiagnosticRing() {
    let marker = "diag-ring-test-\(UUID().uuidString)"
    Logger.log(marker, level: .error)
    XCTAssertTrue(Logger.recentDiagnostics().contains { $0.contains(marker) },
                  "An error-level message must always be retained in the diagnostic ring buffer")
  }

  func testWarningIsCapturedInDiagnosticRing() {
    let marker = "diag-ring-warn-\(UUID().uuidString)"
    Logger.log(marker, level: .warning)
    XCTAssertTrue(Logger.recentDiagnostics().contains { $0.contains(marker) },
                  "A warning-level message must always be retained in the diagnostic ring buffer")
  }

  func testDebugMessageIsNotCapturedInDiagnosticRing() {
    // Low-severity messages are not high-signal for post-mortem diagnostics and must not fill the
    // bounded ring; only warning/error are retained unconditionally.
    let marker = "diag-ring-debug-\(UUID().uuidString)"
    Logger.log(marker, level: .verbose)
    XCTAssertFalse(Logger.recentDiagnostics().contains { $0.contains(marker) },
                   "Verbose messages must not be retained in the always-on diagnostic ring buffer")
  }

  func testDiagnosticRingIsBounded() {
    // Emit well past capacity and confirm the buffer does not grow without bound.
    for i in 0..<500 {
      Logger.log("diag-ring-bound-\(i)", level: .error)
    }
    XCTAssertLessThanOrEqual(Logger.recentDiagnostics().count, 200,
                             "The diagnostic ring buffer must stay bounded")
  }
}

final class PreferenceValidationTests: XCTestCase {

  private let ud = UserDefaults.standard
  // Keys the validator inspects that this suite mutates; saved and restored around each test.
  private let touchedKeys: [Preference.Key] = [.logLevel, .maxVolume, .osdAutoHideTimeout]
  private var saved: [String: Any?] = [:]

  override func setUp() {
    super.setUp()
    for key in touchedKeys {
      saved[key.rawValue] = ud.object(forKey: key.rawValue)
    }
  }

  override func tearDown() {
    for key in touchedKeys {
      if let value = saved[key.rawValue], let value {
        ud.set(value, forKey: key.rawValue)
      } else {
        ud.removeObject(forKey: key.rawValue)
      }
    }
    super.tearDown()
  }

  // MARK: - F27: out-of-range numeric prefs are reported and clamped

  func testOutOfRangeIntegerPrefIsClamped() {
    Preference.set(99, for: .logLevel)          // valid range is 0...3
    Preference.validateNumericPreferences()
    XCTAssertEqual(Preference.integer(for: .logLevel), 3,
                   "An out-of-range integer preference must be clamped into its valid range")
  }

  func testBelowRangeIntegerPrefIsClamped() {
    Preference.set(10, for: .maxVolume)         // valid range is 100...1000
    Preference.validateNumericPreferences()
    XCTAssertEqual(Preference.integer(for: .maxVolume), 100,
                   "A below-range integer preference must be clamped up to its minimum")
  }

  func testOutOfRangeFloatPrefIsClamped() {
    Preference.set(Float(-5), for: .osdAutoHideTimeout)  // valid range is 0...3600
    Preference.validateNumericPreferences()
    XCTAssertEqual(Preference.float(for: .osdAutoHideTimeout), 0,
                   "A below-range float preference must be clamped up to its minimum")
  }

  func testInRangeValueIsLeftUntouched() {
    Preference.set(2, for: .logLevel)
    Preference.set(150, for: .maxVolume)
    Preference.validateNumericPreferences()
    XCTAssertEqual(Preference.integer(for: .logLevel), 2)
    XCTAssertEqual(Preference.integer(for: .maxVolume), 150,
                   "A legitimate in-range value must never be modified by validation")
  }
}
