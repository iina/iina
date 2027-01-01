//
//  MultiOutputDeviceManager.swift
//  iina
//
//  Created for simultaneous playback to multiple audio output devices.
//

import Cocoa
import CoreAudio

/// Combines several CoreAudio output devices into a private stacked aggregate device and exposes the
/// matching mpv `audio-device` name (`<driver>/<uid>`).
///
/// The aggregate is private to this process (mpv runs in the same process), so it does not show up
/// in the system device list and is removed when IINA exits. Each rebuild uses a new UID so that
/// mpv reloads its audio output when the selection changes.
final class MultiOutputDeviceManager {

  /// A CoreAudio output device that can take part in a multi-output device.
  struct OutputDevice: Hashable {
    /// The CoreAudio device ID.
    let deviceID: AudioDeviceID
    /// The CoreAudio device UID. This is also the part of the mpv audio device name after
    /// `<driver>/`.
    let uid: String
    /// The human readable device name (`kAudioObjectPropertyName`).
    let name: String
    /// The device transport type (`kAudioDevicePropertyTransportType`).
    let transportType: UInt32

    var isAirPlay: Bool {
      transportType == kAudioDeviceTransportTypeAirPlay
    }

    var isBluetooth: Bool {
      transportType == kAudioDeviceTransportTypeBluetooth || transportType == kAudioDeviceTransportTypeBluetoothLE
    }

    /// Whether this device has a stable clock and is therefore a good master device for the
    /// aggregate device. Wired devices are preferred over wireless devices, whose clocks may
    /// drift and are drift-compensated instead.
    var masterPriority: Int {
      if transportType == kAudioDeviceTransportTypeBuiltIn { return 0 }
      if isAirPlay || isBluetooth { return 3 }
      if transportType == kAudioDeviceTransportTypeVirtual { return 2 }
      return 1
    }
  }

  static let shared = MultiOutputDeviceManager()

  /// The prefix of the UIDs of aggregate devices created by this class.
  private static let aggregateUIDPrefix = "com.colliderli.iina.multioutput"

  /// The name of the aggregate device shown to CoreAudio/mpv.
  private static let aggregateName = "IINA Multi-Output"

  /// The mpv `audio-device` name (for example `coreaudio/<uid>`) of the aggregate device
  /// currently in use, or `nil` when fewer than two devices are selected.
  private(set) var activeDeviceName: String?

  /// Whether at least two devices are selected in settings.
  var isConfigured: Bool {
    (Preference.stringArray(for: .multiOutputDeviceUIDs) ?? []).count >= 2
  }

  private var aggregateDeviceID: AudioDeviceID = kAudioObjectUnknown
  private var appliedSelection: [String] = []
  private var appliedDriver: String?
  private var appliedLatencySignature: String?
  private var creationCounter = 0
  private var isRefreshing = false
  private var latencyListeners: [(objectID: AudioObjectID, address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = []

  /// The reported output latency of an audio device.
  private struct DeviceLatency {
    /// `kAudioDevicePropertyLatency` plus the latency of all output streams, in frames.
    let frames: Int
    /// The nominal sample rate used to convert `frames` to seconds.
    let sampleRate: Double

    var seconds: Double {
      sampleRate > 0 ? Double(frames) / sampleRate : 0
    }

    var signature: String {
      "\(frames)@\(sampleRate)"
    }
  }

  private init() {
    installDeviceListListener()
  }

  // MARK: - Device enumeration

  /// Returns the output devices that can be combined into a multi-output device.
  ///
  /// Aggregate devices are excluded because an aggregate device cannot contain another aggregate
  /// device. Devices without output channels are excluded because they cannot play audio.
  func availableOutputDevices() -> [OutputDevice] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr else {
      return []
    }
    let count = Int(size) / MemoryLayout<AudioDeviceID>.size
    guard count > 0 else { return [] }
    var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceIDs) == noErr else {
      return []
    }

    var devices: [OutputDevice] = []
    for deviceID in deviceIDs {
      let transportType = uint32Property(deviceID, kAudioDevicePropertyTransportType)
      guard transportType != kAudioDeviceTransportTypeAggregate else { continue }
      guard uint32Property(deviceID, kAudioDevicePropertyDeviceIsAlive) != 0 else { continue }
      guard outputChannelCount(of: deviceID) > 0 else { continue }
      guard       let uid = stringProperty(deviceID, kAudioDevicePropertyDeviceUID),
            let name = stringProperty(deviceID, kAudioObjectPropertyName) else { continue }
      devices.append(OutputDevice(deviceID: deviceID, uid: uid, name: name, transportType: transportType))
    }
    return devices
  }

  /// Returns whether the given mpv audio device name belongs to an aggregate device created by
  /// this class.
  func isMultiOutputDeviceName(_ name: String) -> Bool {
    name.contains(Self.aggregateUIDPrefix)
  }

  // MARK: - Selection handling

  /// Stores the selected device UIDs and applies the new selection to all players.
  func setSelectedUIDs(_ uids: [String]) {
    Preference.set(uids, for: .multiOutputDeviceUIDs)
    refresh()
    applyToAllPlayers()
    NotificationCenter.default.post(name: .iinaAudioDevicesChanged, object: nil)
  }

  /// Clears the multi-output selection, if any, for example when the user selects a single audio
  /// device from the Audio Device menu.
  func clearSelectionIfNeeded() {
    let selectedUIDs = Preference.stringArray(for: .multiOutputDeviceUIDs) ?? []
    guard !selectedUIDs.isEmpty else { return }
    Preference.set([String](), for: .multiOutputDeviceUIDs)
    refresh()
    applyToAllPlayers()
    NotificationCenter.default.post(name: .iinaAudioDevicesChanged, object: nil)
  }

  /// Reconciles the aggregate device with the current selection in settings.
  ///
  /// - Returns: The mpv `audio-device` name to use, or `nil` if multi-output is not active (in
  ///     which case the caller should use its normal audio device selection).
  @discardableResult
  func refresh() -> String? {
    guard !isRefreshing else { return activeDeviceName }
    isRefreshing = true
    defer { isRefreshing = false }

    let selectedUIDs = Preference.stringArray(for: .multiOutputDeviceUIDs) ?? []
    let availableDevices = availableOutputDevices()
    var seenUIDs = Set<String>()
    let selectedDevices = selectedUIDs.compactMap { uid -> OutputDevice? in
      guard seenUIDs.insert(uid).inserted else { return nil }
      return availableDevices.first { $0.uid == uid }
    }

    guard selectedDevices.count >= 2 else {
      if activeDeviceName != nil || aggregateDeviceID != kAudioObjectUnknown {
        Logger.log("Multi-output disabled, destroying aggregate audio device", level: .debug)
      }
      destroyAggregate()
      activeDeviceName = nil
      appliedSelection = []
      appliedDriver = nil
      appliedLatencySignature = nil
      return nil
    }

    let driver = Preference.bool(for: .audioDriverEnableAVFoundation) ? "avfoundation" : "coreaudio"
    let selectedUIDList = selectedDevices.map { $0.uid }
    let latencySignature = makeLatencySignature(for: selectedDevices)
    if aggregateDeviceID != kAudioObjectUnknown,
       appliedSelection == selectedUIDList,
       appliedDriver == driver,
       appliedLatencySignature == latencySignature,
       let activeDeviceName {
      return activeDeviceName
    }

    if aggregateDeviceID != kAudioObjectUnknown {
      Logger.log("Multi-output configuration or output latency changed, rebuilding aggregate audio device", level: .debug)
    }
    destroyAggregate()
    activeDeviceName = nil

    let uid = makeAggregateUID(pattern: selectedUIDList)
    guard let deviceID = createAggregateDevice(for: selectedDevices, uid: uid) else {
      appliedSelection = []
      appliedDriver = nil
      appliedLatencySignature = nil
      return nil
    }

    aggregateDeviceID = deviceID
    appliedSelection = selectedUIDList
    appliedDriver = driver
    appliedLatencySignature = latencySignature
    let deviceName = "\(driver)/\(uid)"
    activeDeviceName = deviceName
    installLatencyListeners(for: selectedDevices)
    Logger.log("""
        Multi-output enabled, using \(deviceName)
          devices: \(selectedDevices.map { "\($0.name) (\($0.uid))" })
          master: \(selectedDevices.min { $0.masterPriority < $1.masterPriority }?.name ?? "?")
        """, level: .debug)
    return deviceName
  }

  /// Applies the current audio device configuration (multi-output or preferred device) to all
  /// players.
  func applyToAllPlayers() {
    Logger.log("Applying audio device to \(PlayerCore.playerCores.count) player(s)", level: .verbose)
    PlayerCore.playerCores.forEach { $0.applyAudioDevicePreference() }
  }

  // MARK: - Aggregate device creation

  private func makeAggregateUID(pattern: [String]) -> String {
    creationCounter += 1
    let joined = pattern.joined(separator: "|")
    var hash: UInt64 = 0xcbf29ce484222325
    for byte in joined.utf8 {
      hash ^= UInt64(byte)
      hash = hash &* 0x100000001b3
    }
    let pid = ProcessInfo.processInfo.processIdentifier
    return "\(Self.aggregateUIDPrefix).\(pid).\(creationCounter).\(String(hash, radix: 16))"
  }

  private func makeLatencySignature(for devices: [OutputDevice]) -> String {
    devices.map { device in
      "\(device.uid):\(outputLatency(of: device.deviceID).signature)"
    }.joined(separator: "|")
  }

  private func createAggregateDevice(for devices: [OutputDevice], uid: String) -> AudioDeviceID? {
    guard devices.count >= 2 else { return nil }
    // Prefer a device with a stable clock as the master device; use drift compensation on all
    // other devices so they stay in sync with the master clock.
    let masterIndex = devices.indices.min { devices[$0].masterPriority < devices[$1].masterPriority } ?? 0
    let masterUID = devices[masterIndex].uid
    let latencies = devices.map { outputLatency(of: $0.deviceID) }
    let aggregateSampleRate = latencies[masterIndex].sampleRate > 0 ? latencies[masterIndex].sampleRate : 48000

    // Wireless outputs such as AirPlay report a much larger latency than built-in speakers. The
    // aggregate does not align these latencies by itself, so delay the faster sub-devices by the
    // difference to keep both outputs in sync.
    let maxLatencySeconds = latencies.map { $0.seconds }.max() ?? 0
    var subDevices: [[String: Any]] = []
    var latencyDescriptions: [String] = []
    for (index, device) in devices.enumerated() {
      let latency = latencies[index]
      let extraSeconds = max(0, maxLatencySeconds - latency.seconds)
      let extraFrames = Int((extraSeconds * aggregateSampleRate).rounded())
      var subDevice: [String: Any] = [
        kAudioSubDeviceUIDKey: device.uid,
        kAudioSubDeviceDriftCompensationKey: device.uid == masterUID ? 0 : 1
      ]
      if extraFrames > 0 {
        subDevice[kAudioSubDeviceExtraOutputLatencyKey] = extraFrames
      }
      subDevices.append(subDevice)
      latencyDescriptions.append(
        "  \(device.name): reported \(String(format: "%.1f", latency.seconds * 1000)) ms, extra \(String(format: "%.1f", Double(extraFrames) / aggregateSampleRate * 1000)) ms"
      )
    }
    let description: [String: Any] = [
      kAudioAggregateDeviceNameKey: Self.aggregateName,
      kAudioAggregateDeviceUIDKey: uid,
      kAudioAggregateDeviceSubDeviceListKey: subDevices,
      kAudioAggregateDeviceMainSubDeviceKey: masterUID,
      kAudioAggregateDeviceIsStackedKey: 1,
      kAudioAggregateDeviceIsPrivateKey: 1
    ]

    var deviceID: AudioDeviceID = kAudioObjectUnknown
    let status = AudioHardwareCreateAggregateDevice(description as CFDictionary, &deviceID)
    guard status == noErr, deviceID != kAudioObjectUnknown else {
      Logger.log("Failed to create multi-output audio device (OSStatus \(status))", level: .error)
      return nil
    }
    Logger.log("""
        Multi-output latency compensation (sample rate \(Int(aggregateSampleRate)) Hz):
        \(latencyDescriptions.joined(separator: "\n"))
        """, level: .debug)
    return deviceID
  }

  private func destroyAggregate() {
    removeLatencyListeners()
    guard aggregateDeviceID != kAudioObjectUnknown else { return }
    let status = AudioHardwareDestroyAggregateDevice(aggregateDeviceID)
    if status != noErr {
      Logger.log("Failed to destroy multi-output audio device (OSStatus \(status))", level: .warning)
    }
    aggregateDeviceID = kAudioObjectUnknown
  }

  // MARK: - Output latency compensation

  /// Returns the latency the system reports for the route from the HAL to the speaker: the device
  /// latency plus the latency of every output stream.
  private func outputLatency(of deviceID: AudioObjectID) -> DeviceLatency {
    let sampleRate = doubleProperty(deviceID, kAudioDevicePropertyNominalSampleRate) ?? 48000
    var frames = Int(uint32Property(deviceID, kAudioDevicePropertyLatency, scope: kAudioDevicePropertyScopeOutput))
    for streamID in outputStreams(of: deviceID) {
      frames += Int(uint32Property(streamID, kAudioStreamPropertyLatency))
    }
    return DeviceLatency(frames: frames, sampleRate: sampleRate)
  }

  private func outputStreams(of deviceID: AudioObjectID) -> [AudioStreamID] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreams,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
      return []
    }
    let count = Int(size) / MemoryLayout<AudioStreamID>.size
    var streams = [AudioStreamID](repeating: 0, count: count)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &streams) == noErr else {
      return []
    }
    return streams
  }

  /// The reported latency of AirPlay devices can change at runtime (for example when the adaptive
  /// AirPlay buffer resizes), so watch it and rebuild the aggregate device to keep the outputs
  /// aligned.
  private func installLatencyListeners(for devices: [OutputDevice]) {
    removeLatencyListeners()
    for device in devices {
      addLatencyListener(objectID: device.deviceID, selector: kAudioDevicePropertyLatency, scope: kAudioDevicePropertyScopeOutput)
      for streamID in outputStreams(of: device.deviceID) {
        addLatencyListener(objectID: streamID, selector: kAudioStreamPropertyLatency, scope: kAudioObjectPropertyScopeGlobal)
      }
    }
  }

  private func addLatencyListener(objectID: AudioObjectID, selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) {
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      self?.latencyPropertiesChanged()
    }
    let status = AudioObjectAddPropertyListenerBlock(objectID, &address, DispatchQueue.main, block)
    if status == noErr {
      latencyListeners.append((objectID, address, block))
    }
  }

  private func removeLatencyListeners() {
    for listener in latencyListeners {
      var address = listener.address
      AudioObjectRemovePropertyListenerBlock(listener.objectID, &address, DispatchQueue.main, listener.block)
    }
    latencyListeners.removeAll()
  }

  private func latencyPropertiesChanged() {
    // Defer so the aggregate device can be torn down safely after the property callback returns.
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      let previousDeviceName = self.activeDeviceName
      self.refresh()
      if previousDeviceName != self.activeDeviceName {
        self.applyToAllPlayers()
      }
      NotificationCenter.default.post(name: .iinaAudioDevicesChanged, object: nil)
    }
  }

  // MARK: - Per-device volume

  /// Returns the output volume scalar (0...1) of a device, or `nil` if the device does not expose
  /// a volume control.
  func volumeScalar(for deviceID: AudioObjectID) -> Float? {
    if let value = floatProperty(deviceID, kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain) {
      return value
    }
    for element in 1...max(1, outputChannelCount(of: deviceID)) {
      if let value = floatProperty(deviceID, kAudioDevicePropertyVolumeScalar, element: UInt32(element)) {
        return value
      }
    }
    return nil
  }

  /// Returns whether the device's output volume can be changed.
  func isVolumeSettable(for deviceID: AudioObjectID) -> Bool {
    if isPropertySettable(deviceID, kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain) {
      return true
    }
    for element in 1...max(1, outputChannelCount(of: deviceID)) {
      if isPropertySettable(deviceID, kAudioDevicePropertyVolumeScalar, element: UInt32(element)) {
        return true
      }
    }
    return false
  }

  /// Sets the output volume scalar (0...1) of a device.
  @discardableResult
  func setVolumeScalar(_ value: Float, for deviceID: AudioObjectID) -> Bool {
    let clamped = min(max(value, 0), 1)
    if setFloatProperty(deviceID, kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain, value: clamped) {
      return true
    }
    var success = false
    for element in 1...max(1, outputChannelCount(of: deviceID)) {
      if setFloatProperty(deviceID, kAudioDevicePropertyVolumeScalar, element: UInt32(element), value: clamped) {
        success = true
      }
    }
    return success
  }

  private func floatProperty(_ deviceID: AudioObjectID, _ selector: AudioObjectPropertySelector, element: UInt32) -> Float? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
    guard AudioObjectHasProperty(deviceID, &address) else { return nil }
    var value: Float32 = 0
    var size = UInt32(MemoryLayout<Float32>.size)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr else {
      return nil
    }
    return value
  }

  private func isPropertySettable(_ deviceID: AudioObjectID, _ selector: AudioObjectPropertySelector, element: UInt32) -> Bool {
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
    guard AudioObjectHasProperty(deviceID, &address) else { return false }
    var settable: DarwinBoolean = false
    guard AudioObjectIsPropertySettable(deviceID, &address, &settable) == noErr else { return false }
    return settable.boolValue
  }

  private func setFloatProperty(_ deviceID: AudioObjectID, _ selector: AudioObjectPropertySelector, element: UInt32, value: Float) -> Bool {
    guard isPropertySettable(deviceID, selector, element: element) else { return false }
    var address = AudioObjectPropertyAddress(
      mSelector: selector, mScope: kAudioDevicePropertyScopeOutput, mElement: element)
    var mutableValue = value
    let status = AudioObjectSetPropertyData(
      deviceID, &address, 0, nil, UInt32(MemoryLayout<Float32>.size), &mutableValue)
    return status == noErr
  }

  // MARK: - CoreAudio helpers

  private func installDeviceListListener() {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    let status = AudioObjectAddPropertyListenerBlock(
      AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { [weak self] _, _ in
        guard let self else { return }
        let previousDeviceName = self.activeDeviceName
        self.refresh()
        if previousDeviceName != self.activeDeviceName {
          self.applyToAllPlayers()
        }
        NotificationCenter.default.post(name: .iinaAudioDevicesChanged, object: nil)
      }
    if status != noErr {
      Logger.log("Failed to add CoreAudio device list listener (OSStatus \(status))", level: .warning)
    }
  }

  private func stringProperty(_ deviceID: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr,
          let value else { return nil }
    return value.takeRetainedValue() as String
  }

  private func uint32Property(_ deviceID: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32 {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: scope,
      mElement: kAudioObjectPropertyElementMain)
    var value: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr else {
      return 0
    }
    return value
  }

  private func doubleProperty(_ deviceID: AudioObjectID, _ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Double? {
    var address = AudioObjectPropertyAddress(
      mSelector: selector,
      mScope: scope,
      mElement: kAudioObjectPropertyElementMain)
    var value: Double = 0
    var size = UInt32(MemoryLayout<Double>.size)
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &value) == noErr else {
      return nil
    }
    return value
  }

  private func outputChannelCount(of deviceID: AudioObjectID) -> Int {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyStreamConfiguration,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(deviceID, &address, 0, nil, &size) == noErr, size > 0 else {
      return 0
    }
    let bufferListPointer = UnsafeMutableRawPointer.allocate(
      byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { bufferListPointer.deallocate() }
    guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, bufferListPointer) == noErr else {
      return 0
    }
    let bufferList = UnsafeMutableAudioBufferListPointer(
      bufferListPointer.assumingMemoryBound(to: AudioBufferList.self))
    return bufferList.reduce(0) { $0 + Int($1.mNumberChannels) }
  }
}
