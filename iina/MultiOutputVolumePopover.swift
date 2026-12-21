//
//  MultiOutputVolumePopover.swift
//  iina
//
//  A popover that lets the user adjust the volume of each audio output device separately and
//  choose which devices take part in the multi-output device.
//

import Cocoa
import CoreAudio

final class MultiOutputVolumeViewController: NSViewController {

  private static let popoverWidth: CGFloat = 340
  private static let contentPadding: CGFloat = 14

  private let stackView = NSStackView()
  private var devices: [MultiOutputDeviceManager.OutputDevice] = []
  private var sliders: [String: NSSlider] = [:]
  private var deviceObserver: NSObjectProtocol?
  private var volumeListeners: [(objectID: AudioObjectID, address: AudioObjectPropertyAddress, block: AudioObjectPropertyListenerBlock)] = []

  override func loadView() {
    view = NSView()
    stackView.translatesAutoresizingMaskIntoConstraints = false
    stackView.orientation = .vertical
    stackView.alignment = .leading
    stackView.spacing = 12
    view.addSubview(stackView)
    NSLayoutConstraint.activate([
      stackView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.contentPadding),
      stackView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.contentPadding),
      stackView.topAnchor.constraint(equalTo: view.topAnchor, constant: Self.contentPadding),
      stackView.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -Self.contentPadding),
      view.widthAnchor.constraint(equalToConstant: Self.popoverWidth)
    ])
  }

  override func viewWillAppear() {
    super.viewWillAppear()
    if deviceObserver == nil {
      deviceObserver = NotificationCenter.default.addObserver(
        forName: .iinaAudioDevicesChanged, object: nil, queue: .main
      ) { [weak self] _ in
        // Rebuilding the rows removes the control that sent the action, so defer the update.
        DispatchQueue.main.async {
          self?.reloadDevices()
        }
      }
    }
    reloadDevices()
  }

  override func viewDidDisappear() {
    super.viewDidDisappear()
    stopObserving()
  }

  deinit {
    stopObserving()
  }

  // MARK: - Rows

  private func stopObserving() {
    if let deviceObserver {
      NotificationCenter.default.removeObserver(deviceObserver)
      self.deviceObserver = nil
    }
    removeVolumeListeners()
  }

  private func reloadDevices() {
    removeVolumeListeners()
    stackView.arrangedSubviews.forEach { subview in
      stackView.removeArrangedSubview(subview)
      subview.removeFromSuperview()
    }
    sliders.removeAll()

    devices = MultiOutputDeviceManager.shared.availableOutputDevices()
    let selectedUIDs = Set(Preference.stringArray(for: .multiOutputDeviceUIDs) ?? [])
    for device in devices {
      let row = makeRow(for: device, isSelected: selectedUIDs.contains(device.uid))
      stackView.addArrangedSubview(row)
      row.widthAnchor.constraint(equalTo: stackView.widthAnchor).isActive = true
    }
    installVolumeListeners()

    view.layoutSubtreeIfNeeded()
    let height = ceil(stackView.fittingSize.height) + Self.contentPadding * 2
    preferredContentSize = NSSize(width: Self.popoverWidth, height: height)
  }

  private func makeRow(for device: MultiOutputDeviceManager.OutputDevice, isSelected: Bool) -> NSView {
    let row = NSStackView()
    row.translatesAutoresizingMaskIntoConstraints = false
    row.orientation = .horizontal
    row.alignment = .centerY
    row.distribution = .fill
    row.spacing = 8
    row.heightAnchor.constraint(greaterThanOrEqualToConstant: 26).isActive = true

    let iconView = NSImageView()
    iconView.translatesAutoresizingMaskIntoConstraints = false
    iconView.image = NSImage.sf(Self.symbolName(for: device), withConfiguration: .init(pointSize: 15, weight: .regular))
    iconView.imageScaling = .scaleProportionallyDown
    iconView.contentTintColor = .secondaryLabelColor
    iconView.setContentHuggingPriority(.required, for: .horizontal)
    iconView.widthAnchor.constraint(equalToConstant: 22).isActive = true
    iconView.heightAnchor.constraint(equalToConstant: 22).isActive = true

    let nameLabel = NSTextField(labelWithString: device.name)
    nameLabel.translatesAutoresizingMaskIntoConstraints = false
    nameLabel.font = .systemFont(ofSize: 13)
    nameLabel.lineBreakMode = .byTruncatingTail
    nameLabel.setContentHuggingPriority(.init(1), for: .horizontal)
    nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    let manager = MultiOutputDeviceManager.shared
    let volume = manager.volumeScalar(for: device.deviceID)
    let slider = NSSlider(value: Double(volume ?? 0), minValue: 0, maxValue: 1,
                          target: self, action: #selector(deviceVolumeChanged(_:)))
    slider.translatesAutoresizingMaskIntoConstraints = false
    slider.controlSize = .small
    slider.isContinuous = true
    slider.refusesFirstResponder = true
    slider.identifier = NSUserInterfaceItemIdentifier(device.uid)
    slider.isEnabled = volume != nil && manager.isVolumeSettable(for: device.deviceID)
    slider.widthAnchor.constraint(equalToConstant: 110).isActive = true
    slider.setContentHuggingPriority(.required, for: .horizontal)
    sliders[device.uid] = slider

    let checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(deviceCheckboxChanged(_:)))
    checkbox.translatesAutoresizingMaskIntoConstraints = false
    checkbox.controlSize = .small
    checkbox.refusesFirstResponder = true
    checkbox.state = isSelected ? .on : .off
    checkbox.identifier = NSUserInterfaceItemIdentifier(device.uid)
    checkbox.setContentHuggingPriority(.required, for: .horizontal)

    row.addArrangedSubview(iconView)
    row.addArrangedSubview(nameLabel)
    row.addArrangedSubview(slider)
    row.addArrangedSubview(checkbox)
    return row
  }

  private static func symbolName(for device: MultiOutputDeviceManager.OutputDevice) -> String {
    switch device.transportType {
    case kAudioDeviceTransportTypeBuiltIn:
      return "laptopcomputer"
    case kAudioDeviceTransportTypeAirPlay:
      return "homepod"
    case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
      return "headphones"
    case kAudioDeviceTransportTypeUSB, kAudioDeviceTransportTypeHDMI,
         kAudioDeviceTransportTypeDisplayPort, kAudioDeviceTransportTypeThunderbolt:
      return "hifispeaker"
    default:
      return "speaker.wave.2.fill"
    }
  }

  // MARK: - Actions

  @objc private func deviceVolumeChanged(_ sender: NSSlider) {
    guard let uid = sender.identifier?.rawValue,
          let device = devices.first(where: { $0.uid == uid }) else { return }
    MultiOutputDeviceManager.shared.setVolumeScalar(Float(sender.doubleValue), for: device.deviceID)
  }

  @objc private func deviceCheckboxChanged(_ sender: NSButton) {
    guard let uid = sender.identifier?.rawValue else { return }
    var selectedUIDs = Preference.stringArray(for: .multiOutputDeviceUIDs) ?? []
    if sender.state == .on {
      if !selectedUIDs.contains(uid) {
        selectedUIDs.append(uid)
      }
    } else {
      selectedUIDs.removeAll { $0 == uid }
    }
    MultiOutputDeviceManager.shared.setSelectedUIDs(selectedUIDs)
  }

  // MARK: - Volume change observation

  private func installVolumeListeners() {
    for device in devices {
      addVolumeListener(objectID: device.deviceID, element: kAudioObjectPropertyElementMain)
      addVolumeListener(objectID: device.deviceID, element: 1)
    }
  }

  private func addVolumeListener(objectID: AudioObjectID, element: UInt32) {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioDevicePropertyVolumeScalar,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: element)
    let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
      DispatchQueue.main.async {
        self?.refreshVolumeValues()
      }
    }
    if AudioObjectAddPropertyListenerBlock(objectID, &address, DispatchQueue.main, block) == noErr {
      volumeListeners.append((objectID, address, block))
    }
  }

  private func removeVolumeListeners() {
    for listener in volumeListeners {
      var address = listener.address
      AudioObjectRemovePropertyListenerBlock(listener.objectID, &address, DispatchQueue.main, listener.block)
    }
    volumeListeners.removeAll()
  }

  private func refreshVolumeValues() {
    // Do not fight the user while they are dragging a slider.
    guard NSEvent.pressedMouseButtons == 0 else { return }
    for device in devices {
      guard let slider = sliders[device.uid],
            let volume = MultiOutputDeviceManager.shared.volumeScalar(for: device.deviceID) else { continue }
      if abs(slider.doubleValue - Double(volume)) > 0.005 {
        slider.doubleValue = Double(volume)
      }
    }
  }
}
