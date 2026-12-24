//
//  VideoTimeTests.swift
//  iinaTests
//
//  Regression tests for F1: libmpv reports NaN/±Inf for `duration`/`time-pos` on live or
//  un-seekable streams. `Int(_: Double)` traps on non-finite input, which previously
//  crashed the main-thread UI timer that formats playback time.
//

import XCTest
@testable import IINA

final class VideoTimeTests: XCTestCase {

  // MARK: - F1: non-finite values must not trap

  func testNonFiniteStringRepresentationDoesNotCrash() {
    // Before the fix each of these trapped in `Int(_: Double)`.
    XCTAssertEqual(VideoTime(Double.nan).stringRepresentation, "00:00")
    XCTAssertEqual(VideoTime(Double.infinity).stringRepresentation, "00:00")
    XCTAssertEqual(VideoTime(-Double.infinity).stringRepresentation, "00:00")
  }

  func testNonFinitePreciseStringRepresentationDoesNotCrash() {
    // The fractional path (precision 1...3) also reaches Int() and fmod().
    XCTAssertFalse(VideoTime(Double.nan).stringRepresentationWithPrecision(3).isEmpty)
    XCTAssertFalse(VideoTime(Double.infinity).stringRepresentationWithPrecision(2).isEmpty)
  }

  func testNonFiniteComparisonDoesNotCrash() {
    let nan = VideoTime(Double.nan)
    let inf = VideoTime(Double.infinity)
    let ten = VideoTime(10)
    // `<` and `==` route through Int(second * 1000); none of these may trap.
    _ = nan < ten
    _ = ten < nan
    _ = inf < ten
    XCTAssertFalse(nan == ten)
    XCTAssertTrue(nan == VideoTime(Double.nan))  // both sanitize to 0
  }

  // MARK: - Finite behavior must be unchanged (regression guard)

  func testFiniteFormattingUnchanged() {
    XCTAssertEqual(VideoTime(0).stringRepresentation, "00:00")
    XCTAssertEqual(VideoTime(65).stringRepresentation, "01:05")
    XCTAssertEqual(VideoTime(3661).stringRepresentation, "1:01:01")
  }

  func testFiniteComparisonUnchanged() {
    XCTAssertTrue(VideoTime(5) < VideoTime(10))
    XCTAssertFalse(VideoTime(10) < VideoTime(5))
    XCTAssertTrue(VideoTime(7) == VideoTime(7))
  }

  // MARK: - F31: division by a zero / non-finite duration must not yield Inf/NaN

  func testDivisionByZeroDurationReturnsNil() {
    // A zero duration (audio-only / mid-load) previously produced ±Inf in the seek bar.
    XCTAssertNil(VideoTime(5) / VideoTime(0))
    XCTAssertNil(VideoTime(0) / VideoTime(0))
  }

  func testDivisionByNonFiniteDurationReturnsNil() {
    XCTAssertNil(VideoTime(5) / VideoTime(Double.infinity))  // non-finite denominator -> nil
  }

  func testDivisionByNilOperandReturnsNil() {
    XCTAssertNil(VideoTime(5) / nil)
    XCTAssertNil(nil / VideoTime(5))
  }

  func testNormalDivisionUnchanged() {
    XCTAssertEqual((VideoTime(30) / VideoTime(120))!, 0.25, accuracy: 0.0001)
  }
}
