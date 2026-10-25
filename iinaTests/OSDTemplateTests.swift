//
//  OSDTemplateTests.swift
//  iinaTests
//
//  Locks F10: OSD Mustache rendering must never crash on a malformed template. OSDMessage
//  .fileStart feeds the raw media filename in as the template string, so a filename containing
//  Mustache syntax must degrade to being shown verbatim rather than trapping a `try!`.
//

import XCTest
@testable import IINA

final class OSDTemplateTests: XCTestCase {

  private let data: [String: String] = [
    "position": "00:01",
    "duration": "10:00",
  ]

  /// A well-formed template still interpolates its values.
  func testValidTemplateRenders() {
    XCTAssertEqual(OSDView.renderTemplate("{{position}} / {{duration}}", with: data),
                   "00:01 / 10:00")
  }

  /// A plain string with no Mustache tags passes through unchanged.
  func testPlainStringPassesThrough() {
    XCTAssertEqual(OSDView.renderTemplate("My Movie.mp4", with: data), "My Movie.mp4")
  }

  /// A filename with an unterminated tag is invalid Mustache; it must not crash and must be
  /// shown verbatim (this is the exact `.fileStart` crash that F10 fixes).
  func testUnterminatedTagReturnsVerbatim() {
    let filename = "movie {{.mp4"
    XCTAssertEqual(OSDView.renderTemplate(filename, with: data), filename)
  }

  /// An unclosed section tag is also invalid; verbatim fallback, no trap.
  func testUnclosedSectionReturnsVerbatim() {
    let filename = "{{#x}}trailer.mkv"
    XCTAssertEqual(OSDView.renderTemplate(filename, with: data), filename)
  }

  /// A standalone double-brace is malformed; must not crash.
  func testBareBracesDoNotCrash() {
    let filename = "{{ }}{{"
    XCTAssertEqual(OSDView.renderTemplate(filename, with: data), filename)
  }
}
