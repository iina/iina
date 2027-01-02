//
//  SubtitleFileWatcher.swift
//  iina
//
//  Created by yangpan on 12/6/26.
//  Copyright © 2026 yangpan. All rights reserved.
//

import Foundation

/// Watches external subtitle files loaded as tracks and invokes a callback when one of them is
/// modified on disk, so that the player can reload the affected tracks without interrupting
/// playback.
///
/// The watcher is resilient against atomic saves: when an editor replaces the subtitle file by
/// renaming a temporary file over it, a `.rename`/`.delete` event is delivered for the watched
/// inode. In that case the stale file descriptor is released and the path is re-opened, so that
/// changes to the new file are still detected.
///
/// All operations must be performed on the main queue.
final class SubtitleFileWatcher {

  /// Called on the main queue when the content of a watched file has changed.
  private let onFileChanged: (String) -> Void

  /// Editors often write a file using several individual write operations, so delay the callback
  /// to only trigger a single reload per save.
  private let debounceInterval: TimeInterval = 0.3

  private var desiredPaths: Set<String> = []
  private var sources: [String: DispatchSourceFileSystemObject] = [:]
  private var pendingCallbacks: [String: DispatchWorkItem] = [:]

  init(onFileChanged: @escaping (String) -> Void) {
    self.onFileChanged = onFileChanged
  }

  deinit {
    sources.values.forEach { $0.cancel() }
  }

  /// Update the set of watched files to match `paths`. Already watched paths are left untouched so
  /// that their file descriptors are not needlessly re-opened on every track list update.
  func setWatchedPaths(_ paths: Set<String>) {
    for removed in desiredPaths.subtracting(paths) {
      stopWatching(path: removed)
    }
    for added in paths.subtracting(desiredPaths) {
      startWatching(path: added)
    }
    desiredPaths = paths
    // Re-arm files whose source died, e.g. the file was deleted and has been recreated.
    for missing in desiredPaths.subtracting(sources.keys) {
      startWatching(path: missing)
    }
  }

  func removeAll() {
    setWatchedPaths([])
  }

  private func startWatching(path: String) {
    let fd = open(path, O_EVTONLY)
    guard fd >= 0 else {
      Logger.log("Cannot watch subtitle file \(path) (errno \(errno))", level: .verbose)
      return
    }
    let source = DispatchSource.makeFileSystemObjectSource(
      fileDescriptor: fd,
      eventMask: [.write, .extend, .delete, .rename, .revoke],
      queue: .main)
    source.setEventHandler { [weak self] in
      self?.handleEvent(path: path, event: source.data)
    }
    source.setCancelHandler { close(fd) }
    source.resume()
    sources[path] = source
  }

  private func stopWatching(path: String) {
    if let source = sources.removeValue(forKey: path) {
      source.cancel()
    }
    pendingCallbacks.removeValue(forKey: path)?.cancel()
  }

  private func handleEvent(path: String, event: DispatchSource.FileSystemEvent) {
    if event.contains(.delete) || event.contains(.rename) || event.contains(.revoke) {
      // The file was replaced or removed, e.g. an editor performed an atomic save.
      stopWatching(path: path)
      startWatching(path: path)
    }
    scheduleCallback(path: path)
  }

  private func scheduleCallback(path: String) {
    // No reload attempt when the file no longer exists, e.g. it was deleted.
    guard FileManager.default.fileExists(atPath: path) else { return }
    pendingCallbacks[path]?.cancel()
    let workItem = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.pendingCallbacks.removeValue(forKey: path)
      self.onFileChanged(path)
    }
    pendingCallbacks[path] = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
  }
}
