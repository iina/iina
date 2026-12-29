//
//  UPnPDownloadManager.swift
//  iina
//
//  Created for UPnP/DLNA support
//  Copyright © 2026 Contributors. All rights reserved.
//

import Cocoa
import UniformTypeIdentifiers

/// Localized UPnP string that falls back to English in languages without a translation.
func upnpString(_ key: String, _ fallback: String) -> String {
  NSLocalizedString(key, value: fallback, comment: fallback)
}

// MARK: - File naming

enum UPnPDownloadNaming {

  private static let extensionsByMIME: [String: String] = [
    "video/mp4": "mp4",
    "video/x-m4v": "m4v",
    "video/x-matroska": "mkv",
    "video/matroska": "mkv",
    "application/x-matroska": "mkv",
    "video/webm": "webm",
    "video/quicktime": "mov",
    "video/x-msvideo": "avi",
    "video/avi": "avi",
    "video/divx": "avi",
    "video/x-ms-wmv": "wmv",
    "video/x-ms-asf": "asf",
    "video/x-flv": "flv",
    "video/mpeg": "mpg",
    "video/mp2t": "ts",
    "video/vnd.dlna.mpeg-tts": "ts",
    "video/3gpp": "3gp",
    "video/ogg": "ogv",
    "audio/mpeg": "mp3",
    "audio/mp3": "mp3",
    "audio/mp4": "m4a",
    "audio/x-m4a": "m4a",
    "audio/aac": "aac",
    "audio/flac": "flac",
    "audio/x-flac": "flac",
    "audio/wav": "wav",
    "audio/x-wav": "wav",
    "audio/wave": "wav",
    "audio/ogg": "ogg",
    "audio/opus": "opus",
    "audio/x-ms-wma": "wma",
    "audio/x-matroska": "mka",
    "audio/webm": "weba",
    "audio/aiff": "aiff",
    "audio/x-aiff": "aiff",
    "image/jpeg": "jpg",
    "image/png": "png",
  ]

  private static let knownExtensions: Set<String> = Set(extensionsByMIME.values).union([
    "mpeg", "m2ts", "mts", "vob", "divx", "rmvb", "rm", "ogm", "mxf", "3g2", "f4v",
    "ape", "wv", "dsf", "dff", "ac3", "dts", "oga", "jpeg", "gif", "heic", "webp", "tif", "tiff", "bmp",
  ])

  static func fileExtension(mimeType: String?) -> String? {
    guard let mime = mimeType?.split(separator: ";").first?
      .trimmingCharacters(in: .whitespaces).lowercased(), !mime.isEmpty else { return nil }
    if let known = extensionsByMIME[mime] { return known }
    guard let type = UTType(mimeType: mime),
          type.conforms(to: .audiovisualContent) || type.conforms(to: .image) else { return nil }
    return type.preferredFilenameExtension
  }

  static func knownExtension(of name: String) -> String? {
    let ext = (name as NSString).pathExtension.lowercased()
    return knownExtensions.contains(ext) ? ext : nil
  }

  static func fileExtension(for item: UPnPItem) -> String? {
    if let url = item.resourceURL, let ext = knownExtension(of: url.lastPathComponent) { return ext }
    return fileExtension(mimeType: item.metadata.mimeType)
  }

  /// A safe local file name built from the item title, with the media extension appended when known.
  static func suggestedFileName(for item: UPnPItem) -> String {
    var name = sanitize(item.title)
    if name.isEmpty {
      name = sanitize(((item.resourceURL?.lastPathComponent ?? "") as NSString).deletingPathExtension)
    }
    if name.isEmpty { name = "DLNA Media" }
    guard let ext = fileExtension(for: item) else { return name }
    if (name as NSString).pathExtension.lowercased() == ext { return name }
    return "\(name).\(ext)"
  }

  static func sanitize(_ raw: String) -> String {
    let forbidden = CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)
    var name = raw.components(separatedBy: forbidden).joined(separator: "-")
      .trimmingCharacters(in: .whitespacesAndNewlines)
    // A leading dot would hide the file in Finder.
    while name.hasPrefix(".") { name.removeFirst() }
    // Leave room under the 255-byte file name limit for an extension and a numeric suffix.
    while name.utf8.count > 230 { name.removeLast() }
    return name.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// Returns `url`, or a numbered variant such as "Movie 2.mkv" when that name is taken.
  static func uniqueURL(for url: URL, isTaken: (URL) -> Bool) -> URL {
    guard isTaken(url) else { return url }
    let folder = url.deletingLastPathComponent()
    let ext = url.pathExtension
    let base = url.deletingPathExtension().lastPathComponent
    var index = 2
    while true {
      let name = ext.isEmpty ? "\(base) \(index)" : "\(base) \(index).\(ext)"
      let candidate = folder.appendingPathComponent(name)
      if !isTaken(candidate) { return candidate }
      index += 1
    }
  }
}

// MARK: - Download manager

/// Downloads UPnP media to disk one file at a time.
/// Lives for the whole app session, so downloads continue while the browser window is hidden.
/// All public members must be used on the main thread.
final class UPnPDownloadManager: NSObject {

  static let shared = UPnPDownloadManager()
  static let didChangeNotification = Notification.Name("UPnPDownloadManagerDidChange")

  struct Request {
    let source: URL
    let destination: URL
    let expectedSize: Int64?
    /// Only true when the user confirmed replacing an existing file in the save panel.
    let overwrite: Bool
    /// Add an extension from the HTTP response, for items whose format was unknown up front.
    var inferExtension = false
  }

  struct Progress {
    let fileName: String
    let index: Int
    let count: Int
    let bytesWritten: Int64
    let totalBytes: Int64?
  }

  struct Summary {
    var saved: [URL] = []
    var failures: [(fileName: String, message: String)] = []
    var cancelled = false
  }

  private enum DownloadError: LocalizedError {
    case httpStatus(Int)
    case incomplete

    var errorDescription: String? {
      switch self {
      case .httpStatus(let code):
        return String(format: upnpString("upnp.download.error.http", "The server returned HTTP %d."), code)
      case .incomplete:
        return upnpString("upnp.download.error.incomplete", "The download ended before the whole file was received.")
      }
    }
  }

  private(set) var progress: Progress?
  /// Result of the most recent batch, kept until dismissed or a new batch starts.
  private(set) var lastSummary: Summary?
  var isActive: Bool { current != nil }

  private var queue: [Request] = []
  private var current: Request?
  private var task: URLSessionDownloadTask?
  private var isSaving = false
  private var batch = Summary()
  private var batchCount = 0
  private var batchIndex = 0
  private var activity: NSObjectProtocol?
  private let subsystem = Logger.makeSubsystem("upnp-download")

  private lazy var session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    configuration.timeoutIntervalForRequest = 60
    configuration.timeoutIntervalForResource = 7 * 24 * 60 * 60
    let delegateQueue = OperationQueue()
    delegateQueue.maxConcurrentOperationCount = 1
    return URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
  }()
  private let requestsLock = NSLock()
  private var requestsByTask: [Int: Request] = [:]
  /// Only touched on the session's serial delegate queue.
  private var lastProgressUpdate = Date.distantPast

  private override init() {
    super.init()
  }

  static func canDownload(_ item: UPnPItem) -> Bool {
    guard item.isPlayable, let scheme = item.resourceURL?.scheme?.lowercased() else { return false }
    return scheme == "http" || scheme == "https"
  }

  /// Whether a queued or running download will write to `url`.
  func isReserved(_ url: URL) -> Bool {
    let path = url.standardizedFileURL.path.lowercased()
    return ([current].compactMap { $0 } + queue).contains { $0.destination.standardizedFileURL.path.lowercased() == path }
  }

  func enqueue(_ requests: [Request]) {
    guard !requests.isEmpty else { return }
    if current == nil {
      batch = Summary()
      batchCount = 0
      batchIndex = 0
      lastSummary = nil
      activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Downloading UPnP media")
    }
    queue.append(contentsOf: requests)
    batchCount += requests.count
    if current == nil {
      startNext()
    } else if let progress {
      self.progress = Progress(fileName: progress.fileName, index: progress.index, count: batchCount,
                               bytesWritten: progress.bytesWritten, totalBytes: progress.totalBytes)
      notify()
    }
  }

  func cancelAll() {
    guard current != nil else { return }
    Logger.log("Cancelling UPnP downloads", subsystem: subsystem)
    queue.removeAll()
    batch.cancelled = true
    // The file being moved into place finishes first, then the batch ends.
    guard !isSaving else { return }
    task?.cancel()
    finishBatch()
  }

  func dismissSummary() {
    lastSummary = nil
    notify()
  }

  private func startNext() {
    guard !queue.isEmpty else {
      finishBatch()
      return
    }
    let request = queue.removeFirst()
    current = request
    batchIndex += 1
    progress = Progress(fileName: request.destination.lastPathComponent, index: batchIndex, count: batchCount,
                        bytesWritten: 0, totalBytes: request.expectedSize.flatMap { $0 > 0 ? $0 : nil })
    Logger.log("Downloading \(request.source.absoluteString) to \(request.destination.path)", subsystem: subsystem)
    let task = session.downloadTask(with: request.source)
    self.task = task
    requestsLock.lock()
    requestsByTask[task.taskIdentifier] = request
    requestsLock.unlock()
    task.resume()
    notify()
  }

  private func finishBatch() {
    detachTask()
    current = nil
    task = nil
    progress = nil
    lastSummary = batch
    if let activity {
      ProcessInfo.processInfo.endActivity(activity)
      self.activity = nil
    }
    notify()
  }

  private func detachTask() {
    if let task {
      requestsLock.lock()
      requestsByTask[task.taskIdentifier] = nil
      requestsLock.unlock()
    }
    task = nil
  }

  private func recordFailure(_ error: Error, for request: Request) {
    Logger.log("Failed to download \(request.source.absoluteString): \(error)", level: .error, subsystem: subsystem)
    batch.failures.append((request.destination.lastPathComponent, error.localizedDescription))
  }

  private func notify() {
    NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
  }

  private func save(_ location: URL, response: URLResponse?, request: Request) throws -> URL {
    let http = response as? HTTPURLResponse
    if let http, !(200...299).contains(http.statusCode) {
      throw DownloadError.httpStatus(http.statusCode)
    }

    let fileManager = FileManager.default
    let written = (try fileManager.attributesOfItem(atPath: location.path)[.size] as? NSNumber)?.int64Value ?? 0
    if let http, http.value(forHTTPHeaderField: "Content-Encoding") == nil,
       http.expectedContentLength > 0, written < http.expectedContentLength {
      throw DownloadError.incomplete
    }

    var destination = request.destination
    var overwrite = request.overwrite
    // Some servers omit both the extension and a useful MIME type from their listing.
    if request.inferExtension {
      let ext = UPnPDownloadNaming.knownExtension(of: response?.suggestedFilename ?? "")
        ?? UPnPDownloadNaming.fileExtension(mimeType: response?.mimeType)
      if let ext {
        destination = destination.appendingPathExtension(ext)
        overwrite = false
      }
    }

    if fileManager.fileExists(atPath: destination.path) {
      if overwrite {
        // replaceItemAt needs both files on the same volume.
        let staging = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                          appropriateFor: destination, create: true)
        defer { try? fileManager.removeItem(at: staging) }
        let staged = staging.appendingPathComponent(destination.lastPathComponent)
        try fileManager.moveItem(at: location, to: staged)
        _ = try fileManager.replaceItemAt(destination, withItemAt: staged)
        return destination
      }
      destination = UPnPDownloadNaming.uniqueURL(for: destination) { fileManager.fileExists(atPath: $0.path) }
    }
    try fileManager.moveItem(at: location, to: destination)
    return destination
  }
}

extension UPnPDownloadManager: URLSessionDownloadDelegate {

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                  totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
    let now = Date()
    guard now.timeIntervalSince(lastProgressUpdate) >= 0.25 else { return }
    lastProgressUpdate = now
    DispatchQueue.main.async {
      guard downloadTask === self.task, let progress = self.progress else { return }
      var total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : progress.totalBytes
      if let known = total, totalBytesWritten > known { total = nil }
      self.progress = Progress(fileName: progress.fileName, index: progress.index, count: progress.count,
                               bytesWritten: totalBytesWritten, totalBytes: total)
      self.notify()
    }
  }

  func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
    requestsLock.lock()
    let request = requestsByTask[downloadTask.taskIdentifier]
    requestsLock.unlock()
    guard let request else { return }

    // The temporary file is deleted when this method returns, and moving it to another volume can be slow.
    let accepted = DispatchQueue.main.sync { () -> Bool in
      guard downloadTask === self.task else { return false }
      self.isSaving = true
      return true
    }
    guard accepted else { return }

    let result = Result { try save(location, response: downloadTask.response, request: request) }
    DispatchQueue.main.async {
      self.isSaving = false
      self.detachTask()
      switch result {
      case .success(let saved):
        self.batch.saved.append(saved)
        Logger.log("Saved UPnP download to \(saved.path)", subsystem: self.subsystem)
      case .failure(let error):
        self.recordFailure(error, for: request)
      }
      self.startNext()
    }
  }

  func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
    DispatchQueue.main.async {
      // Completed and cancelled tasks were already detached from `self.task`.
      guard task === self.task, let request = self.current else { return }
      self.detachTask()
      self.recordFailure(error ?? DownloadError.incomplete, for: request)
      self.startNext()
    }
  }
}

// MARK: - Progress bar

/// Strip shown in the browser while downloads run and after they finish.
final class UPnPDownloadBar: NSView {

  static let height: CGFloat = 36

  private let label = NSTextField(labelWithString: "")
  private let indicator = NSProgressIndicator()
  private let revealButton = NSButton()
  private let actionButton = NSButton()
  private let manager = UPnPDownloadManager.shared
  private var heightConstraint: NSLayoutConstraint!

  init() {
    super.init(frame: .zero)
    translatesAutoresizingMaskIntoConstraints = false

    label.lineBreakMode = .byTruncatingMiddle
    label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize + 1, weight: .regular)
    label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    label.setContentHuggingPriority(.defaultLow, for: .horizontal)

    indicator.style = .bar
    indicator.controlSize = .small
    indicator.minValue = 0
    indicator.maxValue = 1
    let indicatorWidth = indicator.widthAnchor.constraint(equalToConstant: 160)
    indicatorWidth.priority = .defaultHigh
    indicatorWidth.isActive = true

    configure(revealButton, action: #selector(reveal))
    revealButton.title = upnpString("upnp.download.show_in_finder", "Show in Finder")
    configure(actionButton, action: #selector(performAction))

    let stack = NSStackView(views: [label, indicator, revealButton, actionButton])
    stack.orientation = .horizontal
    stack.distribution = .fill
    stack.spacing = 10
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    let separator = NSBox()
    separator.boxType = .separator
    separator.translatesAutoresizingMaskIntoConstraints = false
    addSubview(separator)

    heightConstraint = heightAnchor.constraint(equalToConstant: 0)
    NSLayoutConstraint.activate([
      heightConstraint,
      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
      separator.leadingAnchor.constraint(equalTo: leadingAnchor),
      separator.trailingAnchor.constraint(equalTo: trailingAnchor),
      separator.topAnchor.constraint(equalTo: topAnchor),
    ])

    NotificationCenter.default.addObserver(self, selector: #selector(refresh),
                                           name: UPnPDownloadManager.didChangeNotification, object: nil)
    refresh()
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private func configure(_ button: NSButton, action: Selector) {
    button.bezelStyle = .rounded
    button.controlSize = .small
    button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    button.target = self
    button.action = action
    button.setContentCompressionResistancePriority(.required, for: .horizontal)
    button.setContentHuggingPriority(.required, for: .horizontal)
  }

  @objc private func refresh() {
    if let progress = manager.progress {
      show(progress)
    } else if let summary = manager.lastSummary {
      show(summary)
    } else {
      setVisible(false)
    }
  }

  private func setVisible(_ visible: Bool) {
    isHidden = !visible
    heightConstraint.constant = visible ? Self.height : 0
    if !visible { indicator.stopAnimation(nil) }
  }

  private func show(_ progress: UPnPDownloadManager.Progress) {
    setVisible(true)
    let written = ByteCountFormatter.string(fromByteCount: progress.bytesWritten, countStyle: .file)
    var amount = written
    if let total = progress.totalBytes, total > 0 {
      let fraction = min(Double(progress.bytesWritten) / Double(total), 1)
      indicator.isIndeterminate = false
      indicator.doubleValue = fraction
      amount = String(format: upnpString("upnp.download.amount", "%d%% · %@ of %@"), Int(fraction * 100), written,
                      ByteCountFormatter.string(fromByteCount: total, countStyle: .file))
    } else {
      indicator.isIndeterminate = true
      indicator.startAnimation(nil)
    }
    let heading = progress.count > 1
      ? String(format: upnpString("upnp.download.progress_batch", "Downloading %d of %d: %@"),
               progress.index, progress.count, progress.fileName)
      : String(format: upnpString("upnp.download.progress", "Downloading %@"), progress.fileName)
    setText("\(heading) — \(amount)", isError: false)
    indicator.isHidden = false
    revealButton.isHidden = true
    actionButton.title = NSLocalizedString("general.cancel", comment: "Cancel")
  }

  private func show(_ summary: UPnPDownloadManager.Summary) {
    setVisible(true)
    indicator.stopAnimation(nil)
    indicator.isHidden = true
    revealButton.isHidden = summary.saved.isEmpty
    actionButton.title = NSLocalizedString("general.done", comment: "Done")

    if let failure = summary.failures.first {
      var text = String(format: upnpString("upnp.download.failed", "Couldn’t download %@: %@"),
                        failure.fileName, failure.message)
      if summary.failures.count > 1 {
        text = String(format: upnpString("upnp.download.failed_batch", "%d downloads failed. %@: %@"),
                      summary.failures.count, failure.fileName, failure.message)
      }
      setText(text, isError: true)
      label.toolTip = summary.failures.map { "\($0.fileName): \($0.message)" }.joined(separator: "\n")
    } else if summary.cancelled {
      setText(upnpString("upnp.download.cancelled", "Download cancelled"), isError: false)
    } else if summary.saved.count == 1, let saved = summary.saved.first {
      setText(String(format: upnpString("upnp.download.saved", "Saved %@"), saved.lastPathComponent), isError: false)
      label.toolTip = saved.path
    } else {
      setText(String(format: upnpString("upnp.download.saved_batch", "Saved %d files"), summary.saved.count),
              isError: false)
    }
  }

  private func setText(_ text: String, isError: Bool) {
    label.stringValue = text
    label.toolTip = text
    label.textColor = isError ? .systemRed : .labelColor
  }

  @objc private func reveal() {
    guard let saved = manager.lastSummary?.saved, !saved.isEmpty else { return }
    NSWorkspace.shared.activateFileViewerSelecting(saved)
  }

  @objc private func performAction() {
    if manager.isActive {
      manager.cancelAll()
    } else {
      manager.dismissSummary()
    }
  }
}

extension UPnPDownloadManager {
  /// Ask before quitting while a download is running. Returns `true` when the app may quit.
  func confirmTermination() -> Bool {
    guard isActive else { return true }
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = upnpString("upnp.download.quit.title", "A DLNA download is still in progress.")
    alert.informativeText = upnpString("upnp.download.quit.message", "Quitting now will cancel the download.")
    alert.addButton(withTitle: upnpString("upnp.download.quit.keep", "Keep Downloading"))
    alert.addButton(withTitle: upnpString("upnp.download.quit.confirm", "Quit"))
    guard alert.runModal() == .alertSecondButtonReturn else { return false }
    cancelAll()
    return true
  }
}
