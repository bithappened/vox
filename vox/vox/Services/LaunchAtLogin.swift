import Foundation
import ServiceManagement

/// Opens vox when the user logs in. macOS keeps this setting, so it is read from
/// there every time: the user can also change it in System Settings.
enum LaunchAtLogin {
  /// Registering needs an app bundle. `make run` starts a bare binary.
  static var isAvailable: Bool { Bundle.main.bundlePath.hasSuffix(".app") }

  static var isOn: Bool { SMAppService.mainApp.status == .enabled }

  /// The user switched vox off under Login Items, and only they can undo that.
  static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

  static func set(_ isOn: Bool) throws {
    if isOn {
      try SMAppService.mainApp.register()
    } else {
      try SMAppService.mainApp.unregister()
    }
  }

  static func openLoginItems() { SMAppService.openSystemSettingsLoginItems() }
}
