//
//  URLSchemeSecurityTests.swift
//  iinaTests
//
//  Locks F8: the `iina://` URL scheme allowlist (AppData.safeMPVOptions) must not permit
//  mpv options that can downgrade transport security or exfiltrate data when set from an
//  untrusted link.
//

import XCTest
@testable import IINA

final class URLSchemeSecurityTests: XCTestCase {

  /// These must never be reachable via `iina://...&mpv_<name>=...`.
  func testDangerousNetworkOptionsAreRejected() {
    for option in ["tls-verify", "http-header-fields", "cookies"] {
      XCTAssertFalse(AppData.safeMPVOptions.contains(option),
                     "\(option) must not be in the iina:// allowlist")
    }
  }

  /// Known file-path / script-execution mpv options must never be in the allowlist
  /// (upholding the stated invariant "absolutely no possibility of local file read/write").
  /// This is an explicit denylist rather than a substring match, because benign options
  /// legitimately contain tokens like "file" (e.g. `loop-file`, `vd-lavc-check-hw-profile`).
  func testKnownFileOrScriptOptionsAreRejected() {
    let dangerous = [
      "sub-file", "audio-file", "external-file", "cover-art-files",
      "screenshot-directory", "screenshot-template", "log-file", "dump-stats",
      "cookies-file", "input-conf", "config", "config-dir", "include",
      "script", "scripts", "load-scripts", "script-opts", "ytdl",
    ]
    for option in dangerous {
      XCTAssertFalse(AppData.safeMPVOptions.contains(option),
                     "dangerous file/script option must not be allowlisted: \(option)")
    }
  }

  /// Benign, commonly-needed options should still be allowed (guard against over-removal).
  func testCommonSafeOptionsStillAllowed() {
    for option in ["volume", "start", "aid", "sid", "speed", "user-agent"] {
      XCTAssertTrue(AppData.safeMPVOptions.contains(option),
                    "\(option) should remain allowed")
    }
  }
}
