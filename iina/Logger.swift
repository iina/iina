//
//  Logger.swift
//  iina
//
//  Created by Collider LI on 24/5/2018.
//  Copyright © 2018 lhc. All rights reserved.
//

import Foundation

/// The IINA Logger.
///
/// Logging to a file is controlled by a preference in `Advanced` preferences and by default is disabled.
///
/// The logger takes a two phase approach to handling errors. During initialization of the logger any failure while creating the log directory,
/// creating the log file and opening the file for writing, is treated as a fatal error. The user will be shown an alert and when the user
/// dismisses the alert the application will terminate. Once the logger is successfully initialized errors involving the file are only printed to
/// the console to avoid disrupting playback.
/// - Important: The `createDirIfNotExist` method in `Utilities` **must not** be used by the logger. If an error occurs
///     that method will attempt to report it using the logger. If the logger is still being initialized this will result in a crash. For that reason
///     the logger uses its own similar method.
@objc
class Logger: NSObject {

  class Log: NSObject {
    @objc dynamic let subsystem: String
    @objc dynamic let level: Level
    @objc dynamic let message: String
    @objc dynamic let date: String
    let logString: String

    init(subsystem: String, level: Level, message: String, date: String, logString: String) {
      self.subsystem = subsystem
      self.level = level
      self.message = message
      self.date = date
      self.logString = logString
    }

    override var description: String {
      return logString
    }
  }

  @Atomic static var buffer: [Logger.Log] = []

  /// Capacity of the always-on diagnostic ring buffer (grill F20).
  ///
  /// Warning- and error-level messages are always retained here, even when file logging is disabled
  /// (the default), so that field failures and the uncaught-exception handler have a trail to report.
  /// Kept small and bounded so the capture is cheap and memory use is fixed.
  private static let diagnosticRingCapacity = 200

  /// The always-on ring buffer of recent high-severity log messages, oldest first.
  @Atomic private static var diagnosticRing: [String] = []

  /// Appends a formatted high-severity message to the always-on diagnostic ring buffer, evicting the
  /// oldest entries once `diagnosticRingCapacity` is exceeded.
  private static func recordDiagnostic(_ string: String) {
    $diagnosticRing.withLock {
      $0.append(string)
      if $0.count > diagnosticRingCapacity {
        $0.removeFirst($0.count - diagnosticRingCapacity)
      }
    }
  }

  /// A snapshot of the recent warning/error messages, oldest first.
  ///
  /// Always available — independent of whether the user enabled file logging — so it can be folded
  /// into a crash report or diagnostics dump.
  static func recentDiagnostics() -> [String] { diagnosticRing }

  class Subsystem: RawRepresentable {
    let rawValue: String
    let image: NSImage?
    var added = false

    static let general = Subsystem(rawValue: "iina", symbolName: ["star.fill"])

    required convenience init(rawValue: String) {
      self.init(rawValue: rawValue, symbolName: [])
    }

    init(rawValue: String, symbolName: [String] = []) {
      self.rawValue = rawValue
      self.image = .sf(symbolName)
    }
  }

  @Atomic static var subsystems: [Subsystem] = [.general]

  static func makeSubsystem(_ rawValue: String, _ symbolName: [String] = []) -> Subsystem {
    $subsystems.withLock() { subsystems in
      for (index, subsystem) in subsystems.enumerated() {
        // The first subsystem will always be "iina"
        if index == 0 { continue }
        if rawValue < subsystem.rawValue {
          let newSubsystem = Subsystem(rawValue: rawValue, symbolName: symbolName)
          subsystems.insert(newSubsystem, at: index)
          return newSubsystem
        } else if rawValue == subsystem.rawValue {
          return subsystem
        }
      }
      let newSubsystem = Subsystem(rawValue: rawValue, symbolName: symbolName)
      subsystems.append(newSubsystem)
      return newSubsystem
    }
  }

  @objc
  enum Level: Int, Comparable, CustomStringConvertible, CaseIterable, InitializingFromKey {

    static var defaultValue = Level.debug

    static func < (lhs: Level, rhs: Level) -> Bool {
      return lhs.rawValue < rhs.rawValue
    }

    /// The minimum level the logger emits at, cached so the log path need not read preferences.
    ///
    /// - Important: This must **not** read a preference from its initializer. A preference read
    ///     re-delivers pending CFPreferences KVO notifications, which re-enters
    ///     `AppDelegate.observeValue(forKeyPath:…)`; if that is the first access to this property, the
    ///     re-entrant access hits the very `dispatch_once` token still running this initializer and
    ///     traps with "BUG IN CLIENT OF LIBDISPATCH: trying to lock recursively". The value is seeded
    ///     from preferences once at startup instead — see `AppDelegate.applicationWillFinishLaunching`.
    static var preferred: Level = defaultValue

    init?(key: Preference.Key) {
      self.init(rawValue: Preference.integer(for: key))
    }

    case verbose = 0
    case debug
    case warning
    case error

    var description: String {
      switch self {
      case .verbose: return "verbose"
      case .debug: return "debug"
      case .warning: return "warning"
      case .error: return "error"
      }
    }

    var shortForm: String {
      switch self {
      case .verbose: return "v"
      case .debug: return "d"
      case .warning: return "w"
      case .error: return "e"
      }
    }

    var color: NSColor {
      switch self {
      case .verbose: return .systemGray
      case .debug: return .systemGreen
      case .warning: return .systemYellow
      case .error: return .systemRed
      }
    }
  }

  static let enabled = Preference.bool(for: .enableAdvancedSettings) && Preference.bool(for: .enableLogging)

  static let logDirectory: URL = {
    // get path
    let libraryPaths = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)
    guard let libraryPath = libraryPaths.first else {
      fatalDuringInit("Cannot get path to Logs directory: \(libraryPaths)")
    }
    let logsUrl = libraryPath.appendingPathComponent("Logs", isDirectory: true)
    let bundleID = Bundle.main.bundleIdentifier!
    let appLogsUrl = logsUrl.appendingPathComponent(bundleID, isDirectory: true)

    // MUST NOT use the similar method in Utilities as that method uses Logger methods. Logger
    // methods must not ever be called while the logger is still initializing.
    createDirIfNotExist(url: logsUrl)

    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd-HH-mm-ss"
    let timeString  = formatter.string(from: Date())
    let token = Utility.ShortCodeGenerator.getCode(length: 6)
    let sessionDirName = "\(timeString)_\(token)"
    let sessionDir = appLogsUrl.appendingPathComponent(sessionDirName, isDirectory: true)

    // MUST NOT use the similar method in Utilities. See above for reason.
    createDirIfNotExist(url: sessionDir)
    return sessionDir
  }()

  private static let logFile: URL = logDirectory.appendingPathComponent("iina.log")

  private static let loggerSubsystem = Logger.makeSubsystem("logger")

  private static var logFileHandle: FileHandle? = {
    FileManager.default.createFile(atPath: logFile.path, contents: nil, attributes: nil)
    do {
      return try FileHandle(forWritingTo: logFile)
    } catch  {
      fatalDuringInit("Cannot open log file \(logFile.path) for writing: \(error.localizedDescription)")
    }
  }()

  private static let dateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss.SSS"
    return formatter
  }()

  // Must coordinate closing of the log file to avoid writing to a closed file handle.
  private static let lock = Lock()

  /// Closes the log file, if logging is enabled,
  /// - Important: Currently IINA does not coordinate threads during termination. This results in a race condition as to whether
  ///     a thread will attempt to log a message after the log file has been closed or not.  Previously this was triggering crashes due
  ///     to writing to a closed file handle. The logger now uses a lock to coordinate closing of the log file. If a log message is logged
  ///     after the log file is closed it will only be logged to the console.
  static func closeLogFile() {
    guard enabled else { return }
    // Lock to avoid closing the log file while another thread is writing to it.
    lock.withLock {
      guard let fileHandle = logFileHandle else { return }
      do {
        // The deprecated method is used instead of the new close method that throws swift exceptions
        // because testing with the new write method found it failed to convert all objective-c
        // exceptions to swift exceptions.
        try ObjcUtils.catchException { fileHandle.closeFile() }
      } catch {
        // Unusual, but could happen if closing causes a buffer to be flushed to a full disk.
        print(formatMessage("Cannot close log file \(logFile.path): \(error.localizedDescription)",
                            .error, Logger.loggerSubsystem, true))
      }
      logFileHandle = nil
    }
  }

  /// Creates a directory at the specified URL along with any nonexistent parent directories.
  ///
  /// If the directory cannot be created then this method will treat the failure as a fatal error. The user will be shown an alert and when
  /// the user dismisses the alert the application will terminate.
  /// - Parameter url: A file URL that specifies the directory to create.
  /// - Important: This method is designed to be usable during logger initialization. The similar method found in `Utilities`
  ///     **must not** be used. If an error occurs that method will attempt to report it using the logger. As the logger is still being
  ///     initialized this will result in a crash.
  private static func createDirIfNotExist(url: URL) {
    do {
      try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)
    } catch {
      fatalDuringInit("Cannot create directory \(url): \(error.localizedDescription)")
    }
  }

  private static func formatMessage(_ message: String, _ level: Level, _ subsystem: Subsystem,
                                    _ appendNewlineAtTheEnd: Bool, _ date: Date = Date()) -> String {
    let time = dateFormatter.string(from: date)
    return "\(time) [\(subsystem.rawValue)][\(level.shortForm)] \(message)\(appendNewlineAtTheEnd ? "\n" : "")"
  }

  /// Whether the logger is emitting messages at the given level.
  /// - Parameter level: The log level to check.
  /// - Returns: `true` if messages at the given level will be emitted; `false` if the logger is suppressing messages at this level.
  static func isEmitting(_ level: Level) -> Bool {
    #if !DEBUG
    guard enabled else { return  false }
    #endif
    return Level.preferred <= level
  }

  /// Log a message.
  ///
  /// Emit a message to the log file if logging is enabled and logging is configured to log messages at the given level.
  /// - Important: The message is passed as a closure instead of a `String` so that if the message includes string interpolations
  ///     the evaluation of the expressions and construction of the string can be delayed until it is known that the message will be
  ///     written to the log file and not discarded due to logging either being disabled or configured to not emit messages at the given
  ///     level. This method uses [autoclosure](https://docs.swift.org/swift-book/documentation/the-swift-programming-language/closures/#Autoclosures) so that
  ///     callers do not to need to supply an explicit closure.
  /// - Parameters:
  ///   - message: A closure that when executed gives the message to log.
  ///   - level: The log level of the message.
  ///   - subsystem: The subsystem emitting this message.
  static func log(_ message: @autoclosure () -> String, level: Level = .debug,
                  subsystem: Subsystem = .general) {
    log(message, level: level, subsystem: subsystem)
  }

  /// Log a message.
  ///
  /// Emit a message to the log file if logging is enabled and logging is configured to log messages at the given level.
  /// - Important: The message is passed as a closure instead of a `String` so that if the message includes string interpolations
  ///     the evaluation of the expressions and construction of the string can be delayed until it is known that the message will be
  ///     written to the log file and not discarded due to logging either being disabled or configured to not emit messages at the given
  ///     level.
  /// - Note: This method is intended to only be called by the above `log` method and utility `log` methods used in some
  ///     classes to supply the subsystem associated with that class.
  /// - Parameters:
  ///   - message: A closure that when executed gives the message to log.
  ///   - level: The log level of the message.
  ///   - subsystem: The subsystem emitting this message.
  static func log(_ message: () -> String, level: Level = .debug, subsystem: Subsystem = .general) {
    // Warnings and errors are always captured into the in-memory diagnostic ring buffer, even when
    // file logging is disabled, so field failures leave a trail (grill F20). The remainder of this
    // method — the UI log buffer, the console echo and the log file — stays gated on the existing
    // conditions so this change does not alter normal logging behavior or hot-path cost.
    let captureDiagnostic = level >= .warning

    #if !DEBUG
    guard enabled || captureDiagnostic else { return }
    #endif

    let meetsConfiguredLevel = level.rawValue >= Preference.integer(for: .logLevel)
    guard meetsConfiguredLevel || captureDiagnostic else { return }

    // Now that we know the message will not be discarded, call the closure to construct the message
    // string to log. The autoclosure is evaluated exactly once.
    let message = message()

    let date = Date()
    let string = formatMessage(message, level, subsystem, true, date)

    if captureDiagnostic {
      recordDiagnostic(string)
    }

    // Below here is the normal logging path. Skip it when the message is present only because of the
    // always-on diagnostic capture (file logging off, or below the configured level).
    #if !DEBUG
    guard enabled, meetsConfiguredLevel else { return }
    #else
    guard meetsConfiguredLevel else { return }
    #endif

    let log = Log(subsystem: subsystem.rawValue, level: level, message: message, date: dateFormatter.string(from: date), logString: string)

    $buffer.withLock {
      $0.append(log)
    }
    Task { @MainActor in
      NotificationCenter.default.post(name: .iinaLogAppended, object: nil)
    }

    print(string, terminator: "")

    #if DEBUG
    guard enabled else { return }
    #endif

    guard let data = string.data(using: .utf8) else {
      print(formatMessage("Cannot encode log string!", .error, Logger.loggerSubsystem, false))
      return
    }
    // Lock to prevent the log file from being closed by another thread while writing to it.
    lock.withLock() {
      // The logger may be called after it has been closed.
      guard let logFileHandle else { return }
      do {
        // The deprecated write method is used instead of the replacement method that throws swift
        // exceptions because testing the new method with macOS 12.5.1 showed that method failed to
        // turn all objective-c exceptions into swift exceptions. The exception thrown for writing
        // to a closed channel was not picked up by the catch block.
        try ObjcUtils.catchException { logFileHandle.write(data) }
      } catch {
        print(formatMessage("Cannot write to log file: \(error.localizedDescription)", .error,
                            Logger.loggerSubsystem, false))
      }
    }
  }

  static func ensure(_ condition: @autoclosure () -> Bool, _ errorMessage: String = "Assertion failed in \(#line):\(#file)", _ cleanup: () -> Void = {}) {
    guard condition() else {
      log(errorMessage, level: .error)
      showAlertAndExit(errorMessage, cleanup)
    }
  }

  static func fatal(_ message: String, _ cleanup: () -> Void = {}) -> Never {
    log(message, level: .error)
    log(Thread.callStackSymbols.joined(separator: "\n"))
    showAlertAndExit(message, cleanup)
  }

  /// Reports a fatal error during logger initialization and stops execution.
  ///
  /// This method will print the given error message to the console and then show an alert to the user. When the user dismisses the
  /// alert this method will terminate the process with an exit code of one.
  /// - Parameter message: The fatal error to report.
  /// - Important: This method differs from the method `fatal` in that it is designed to be safe to call during logger initialization
  ///     and therefore intentionally avoids attempting to log the fatal error message.
  private static func fatalDuringInit(_ message: String) -> Never {
    print(formatMessage(message, .error, Logger.loggerSubsystem, true))
    showAlertAndExit(message)
  }

  private static func showAlertAndExit(_ message: String, _ cleanup: () -> Void = {}) -> Never {
    Utility.showAlert("fatal_error", arguments: [message])
    cleanup()
    exit(1)
  }

  // MARK: - Crash reporting (grill F20)

  /// Installs an uncaught-exception handler so an Objective-C exception that would otherwise
  /// terminate the app without a trace instead logs its reason and stack, and writes a crash report
  /// containing the recent diagnostic messages.
  ///
  /// - Important: `NSSetUncaughtExceptionHandler` only catches Objective-C `NSException`s (e.g. from
  ///     AppKit), not Swift runtime traps. It is nevertheless a meaningful trail for the class of
  ///     field failures that currently vanish silently. Call this as early as possible during launch.
  static func setupCrashReporting() {
    NSSetUncaughtExceptionHandler { exception in
      let header = """
        Uncaught exception: \(exception.name.rawValue)
        Reason: \(exception.reason ?? "(none)")
        Call stack:
        \(exception.callStackSymbols.joined(separator: "\n"))
        """
      Logger.log(header, level: .error)
      Logger.writeCrashReport(header: header)
    }
  }

  /// Writes a crash report — the given header plus the recent diagnostic messages — to a file under
  /// the app's Logs directory. Written synchronously and independently of whether file logging is
  /// enabled, so it survives even on a default (logging-off) configuration.
  static func writeCrashReport(header: String) {
    let libraryPaths = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)
    guard let libraryPath = libraryPaths.first, let bundleID = Bundle.main.bundleIdentifier else {
      return
    }
    let crashDir = libraryPath
      .appendingPathComponent("Logs", isDirectory: true)
      .appendingPathComponent(bundleID, isDirectory: true)
      .appendingPathComponent("Crashes", isDirectory: true)
    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd-HH-mm-ss"
    let fileURL = crashDir.appendingPathComponent("crash_\(formatter.string(from: Date())).log")
    let contents = header + "\n\n--- Recent diagnostics ---\n"
      + recentDiagnostics().joined(separator: "\n") + "\n"
    // Best-effort: the process is about to die, so failures here are not actionable.
    try? FileManager.default.createDirectory(at: crashDir, withIntermediateDirectories: true)
    try? contents.data(using: .utf8)?.write(to: fileURL)
  }
}
