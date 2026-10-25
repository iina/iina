//
//  AspectTests.swift
//  iinaTests
//
//  Regression tests for F7: Aspect(string:) previously returned a non-nil instance with an
//  unset `size` when the inner parse did not run, and accepted zero dimensions — both of
//  which lead to a crash or an infinite/NaN ratio when `value`/`width`/`height` are read.
//

import XCTest
@testable import IINA

final class AspectTests: XCTestCase {

  func testValidRatios() {
    let a = Aspect(string: "16:9")
    XCTAssertNotNil(a)
    XCTAssertEqual(a!.width, 16)
    XCTAssertEqual(a!.height, 9)
    XCTAssertEqual(a!.value, 16.0 / 9.0, accuracy: 1e-6)

    let b = Aspect(string: "1.85:1")
    XCTAssertNotNil(b)
    XCTAssertEqual(b!.value, 1.85, accuracy: 1e-6)
  }

  func testMalformedReturnsNil() {
    XCTAssertNil(Aspect(string: ""))
    XCTAssertNil(Aspect(string: "16"))
    XCTAssertNil(Aspect(string: "16:"))
    XCTAssertNil(Aspect(string: "abc"))
    XCTAssertNil(Aspect(string: "16:9:2"))
    XCTAssertNil(Aspect(string: "16x9"))
  }

  func testZeroDimensionsReturnNil() {
    // These match the ratio regex but would yield a 0 width/height (∞ or NaN ratio).
    XCTAssertNil(Aspect(string: "16:0"))
    XCTAssertNil(Aspect(string: "0:9"))
    XCTAssertNil(Aspect(string: "0:0"))
  }

  func testNonNilAspectAlwaysHasFiniteValue() {
    // The core guarantee of the fix: any non-nil Aspect has a finite, positive ratio.
    for s in ["16:9", "4:3", "2.39:1", "1:1", "21:9"] {
      guard let a = Aspect(string: s) else {
        XCTFail("expected non-nil for \(s)")
        continue
      }
      XCTAssertTrue(a.value.isFinite && a.value > 0, "value for \(s) must be finite and positive")
    }
  }
}
