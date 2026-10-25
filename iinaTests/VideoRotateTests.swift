//
//  VideoRotateTests.swift
//  iinaTests
//
//  Locks part of F18: PlayerCore.setVideoRotate guards on AppData.rotations membership.
//  The previous `AppData.rotations.firstIndex(of: degree)! >= 0` trapped whenever `degree`
//  was not a whitelisted rotation (the force-unwrap of a nil index). This pins the predicate
//  the fixed guard relies on: canonical rotations are members (valid rotates still pass
//  through) and off-whitelist degrees are rejected without trapping.
//

import XCTest
@testable import IINA

final class VideoRotateTests: XCTestCase {

  /// Every canonical rotation must be accepted by the `contains` guard.
  func testCanonicalRotationsAreAccepted() {
    for degree in [0, 90, 180, 270] {
      XCTAssertTrue(AppData.rotations.contains(degree),
                    "\(degree)° should be a valid rotation")
    }
  }

  /// Off-whitelist degrees must be rejected — and, crucially, evaluating the guard on them
  /// must not trap (the exact crash F18 removes).
  func testInvalidRotationsAreRejectedWithoutTrapping() {
    for degree in [45, -90, 360, 1, Int.max, Int.min] {
      XCTAssertFalse(AppData.rotations.contains(degree),
                     "\(degree)° should not be a valid rotation")
    }
  }
}
