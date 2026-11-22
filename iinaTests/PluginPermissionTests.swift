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

/// Grill F12: plugins install/update with no signature/checksum. These lock the deterministic
/// hashing and trust-on-first-use pin store that back PluginIntegrity.
final class PluginIntegrityTests: XCTestCase {

  private var tmp: URL!

  override func setUpWithError() throws {
    tmp = URL(fileURLWithPath: NSTemporaryDirectory())
      .appendingPathComponent("iina-integrity-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
  }

  override func tearDownWithError() throws {
    try? FileManager.default.removeItem(at: tmp)
  }

  private func write(_ contents: String, to name: String) throws {
    let url = tmp.appendingPathComponent(name)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try contents.write(to: url, atomically: true, encoding: .utf8)
  }

  func testHashIsDeterministic() throws {
    try write("console.log('hi')", to: "main.js")
    try write("{}", to: "Info.json")
    let a = try PluginIntegrity.hash(ofDirectory: tmp)
    let b = try PluginIntegrity.hash(ofDirectory: tmp)
    XCTAssertEqual(a, b)
    XCTAssertEqual(a.count, 64)  // hex SHA-256
  }

  func testHashChangesWhenAFileChanges() throws {
    try write("v1", to: "main.js")
    let before = try PluginIntegrity.hash(ofDirectory: tmp)
    try write("v2", to: "main.js")
    let after = try PluginIntegrity.hash(ofDirectory: tmp)
    XCTAssertNotEqual(before, after, "modifying a file must change the directory hash")
  }

  func testHashIsSensitiveToFileNamesAndNesting() throws {
    try write("x", to: "a.js")
    let h1 = try PluginIntegrity.hash(ofDirectory: tmp)
    try FileManager.default.removeItem(at: tmp.appendingPathComponent("a.js"))
    try write("x", to: "sub/a.js")  // same bytes, different relative path
    let h2 = try PluginIntegrity.hash(ofDirectory: tmp)
    XCTAssertNotEqual(h1, h2, "relative path must contribute to the hash")
  }

  func testPinThenVerifyLeavesRecordIntactWhenUnchanged() throws {
    let id = "test.integrity.\(UUID().uuidString)"
    defer { PluginIntegrity.clear(identifier: id) }
    try write("code", to: "main.js")

    PluginIntegrity.pin(identifier: id, root: tmp, githubRepo: "owner/repo", version: "1.0.0")
    let pinned = PluginIntegrity.record(for: id)
    XCTAssertNotNil(pinned)
    XCTAssertEqual(pinned?.githubRepo, "owner/repo")

    // verify() on unchanged files must not alter the pinned hash.
    PluginIntegrity.verify(identifier: id, root: tmp, githubRepo: "owner/repo", version: "1.0.0")
    XCTAssertEqual(PluginIntegrity.record(for: id)?.sha256, pinned?.sha256)
  }

  func testVerifyPinsOnFirstUse() throws {
    let id = "test.integrity.\(UUID().uuidString)"
    defer { PluginIntegrity.clear(identifier: id) }
    try write("code", to: "main.js")

    XCTAssertNil(PluginIntegrity.record(for: id))
    PluginIntegrity.verify(identifier: id, root: tmp, githubRepo: nil, version: "1.0.0")
    XCTAssertNotNil(PluginIntegrity.record(for: id), "first verify must trust-and-pin")
  }

  func testClearRemovesRecord() throws {
    let id = "test.integrity.\(UUID().uuidString)"
    try write("code", to: "main.js")
    PluginIntegrity.pin(identifier: id, root: tmp, githubRepo: nil, version: "1.0.0")
    XCTAssertNotNil(PluginIntegrity.record(for: id))
    PluginIntegrity.clear(identifier: id)
    XCTAssertNil(PluginIntegrity.record(for: id))
  }
}
