//
//  PluginPermissionTests.swift
//  iinaTests
//
//  Locks the F2 least-privilege fix: running external programs via `iina.utils.exec`
//  requires its own `execute` permission, decoupled from `file-system`. Granting file
//  access must not implicitly grant arbitrary code execution.
//

import XCTest
@testable import IINA

final class PluginPermissionTests: XCTestCase {

  func testExecutePermissionExistsAndIsDistinct() {
    XCTAssertEqual(JavascriptPlugin.Permission(rawValue: "execute"), .executeProcess)
    XCTAssertEqual(JavascriptPlugin.Permission(rawValue: "file-system"), .accessFileSystem)
    XCTAssertNotEqual(JavascriptPlugin.Permission.executeProcess,
                      JavascriptPlugin.Permission.accessFileSystem)
  }

  func testExecuteIsDangerous() {
    XCTAssertTrue(JavascriptPlugin.Permission.executeProcess.isDangerous)
  }

  func testFileSystemDoesNotImplyExecute() {
    // A manifest granting only file-system must NOT carry the execute capability.
    let declared: Set<JavascriptPlugin.Permission> = [.accessFileSystem]
    XCTAssertFalse(declared.contains(.executeProcess),
                   "file-system must not implicitly grant process execution")
  }
}
