//
//  SettingsPageNetwork.swift
//  iina
//
//  Created by Hechen Li on 2026-01-31.
//  Copyright © 2026 lhc. All rights reserved.
//

class SettingsPageNetwork: SettingsPage {
  private let prefObserver = Preference.Observer()

  /// Live status line under the proxy input, updated when the value changes.
  private lazy var proxyStatusLabel: NSTextField = {
    let label = NSTextField(labelWithString: "")
    label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    label.textColor = .secondaryLabelColor
    label.makeMultiLine()
    label.translatesAutoresizingMaskIntoConstraints = false
    return label
  }()

  /// Wraps the status label so it lines up with the description above it.
  private lazy var proxyStatusView: NSView = {
    let view = NSView()
    view.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(proxyStatusLabel)
    proxyStatusLabel.padding(.leading(30), .vertical(4), .trailing(8))
    return view
  }()

  override var identifier: String {
    "network"
  }
  
  override var title: String {
    return NSLocalizedString("preference.network", comment: "Network")
  }

  override var image: NSImage {
    return .sf("globe", withConfiguration: symbolConfiguration)!
  }

  override var localizationTable: String {
    "SettingsNetworkLocalizable"
  }

  override func pageLoaded() {
    // refresh ytdl section
    if let view = labeledViews["ytdl"], JavascriptPlugin.hasYTDL {
      setControlsEnabled(in: view, enabled: false, skipping: nil)
    }

    prefObserver.add(.httpProxy, runNow: true) { [weak self] _ in
      PlayerCore.syncProxyEnvironment()
      self?.updateProxyStatusLabel()
    }
  }

  /// Show the effective proxy under the input: either the address that new playback will use,
  /// or a hint that the proxy is off. Updates live as the value changes.
  private func updateProxyStatusLabel() {
    if let proxy = Preference.string(for: .httpProxy), !proxy.isEmpty {
      proxyStatusLabel.stringValue = String(
        format: NSLocalizedString("settings.httpProxy.status.applied", comment: "Proxy status; %@ is the proxy address"),
        PlayerCore.normalizedProxyAddress(proxy))
    } else {
      proxyStatusLabel.stringValue = NSLocalizedString("settings.httpProxy.status.disabled", comment: "Proxy status; shown when no proxy is set")
    }
  }

  override func content() -> [SettingsSection] {
    return sections {
      sectionCache()
      sectionNetwork()
      sectionYTDL()
    }
  }

  private func sectionCache() -> SettingsSection {
    return section {
      SettingsList(title: .text_Cache) {
        SettingsItem.Switch()
          .image(name: ["inset.filled.topthird.middlethird.bottomthird.rectangle", ""])
          .bindTo(.enableCache)
          .withDetailView {
            SettingsItem.Switch()
              .bindTo(.cachePauseInitial)
              .hasDescription()
              .withHelpLink(AppData.mpvManualLink.appending("/#options-cache-pause-initial"))
            SettingsItem.Input()
              .bindTo(.cachePauseWait)
              .range(0...3.4028234663853e+38, allowsFloats: true)
              .hasDescription()
              .withHelpLink(AppData.mpvManualLink.appending("/#options-cache-pause-wait"))
            SettingsItem.Input()
              .bindTo(.secPrefech)
              .range(0...Double(Int.max))  // Option is a double, but IINA treats it as Int.
              .hasDescription()
              .withHelpLink(AppData.mpvManualLink.appending("/#options-cache-secs"))
            SettingsItem.Input()
              .bindTo(.defaultCacheSize)
              .range(0...4.5035996273705078125e+15)  // Option is in bytes, but IINA uses kibibytes.
              .hasDescription()
              .withHelpLink(AppData.mpvManualLink.appending("/#options-demuxer-max-bytes"))
          }
        SettingsItem.Switch()
          .image(name: "custom.progress.indicator.rectangle")
          .bindTo(.showBufferingThrobber)
        SettingsItem.Switch()
          .bindTo(.showSeekingThrobber)
      }
    }
  }

  private func sectionNetwork() -> SettingsSection {
    return section {
      SettingsList(title: .text_Network) {
        SettingsItem.LongInput()
          .bindTo(.userAgent)
          .image(name: ["person.crop.circle"])
        SettingsItem.LongInput()
          .bindTo(.httpProxy)
          .image(name: ["rectangle.connected.to.line.below"])
          .hasDescription()
        SettingsItem.Custom()
          .view(proxyStatusView)
        SettingsItem.PopupButton()
          .bindTo(.transportRTSPThrough, ofType: Preference.RTSPTransportation.self)
      }
    }
  }

  private func sectionYTDL() -> SettingsSection {
    return section(label: "ytdl") {
      SettingsList(title: .text_YTDL) {
        SettingsItem.General(title: .text_onlineMediaPluginAdvice)
          .image(name: "puzzlepiece.extension")
          .hasDescription(content: .text_ytdlWarning)
      }
      SettingsList {
        SettingsItem.Switch()
          .bindTo(.ytdlEnabled)
          .image(name: "square.and.arrow.down")
          .withHelpLink(AppData.ytdlHelpLink)
          .withDetailView {
            SettingsItem.LongInput()
              .bindTo(.ytdlSearchPath)
              .hasDescription()
            SettingsItem.LongInput()
              .bindTo(.ytdlRawOptions)
              .hasDescription()
          }
      }
    }
  }
}

