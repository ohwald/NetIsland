import Foundation
import ServiceManagement

/// Login Item toggle via SMAppService (macOS 13+). Requires the installed
/// .app bundle; fails softly when running unpackaged from `swift run`.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            return true
        } catch {
            let msg = "LaunchAtLogin: " + error.localizedDescription + "\n"
            FileHandle.standardError.write(Data(msg.utf8))
            return false
        }
    }
}
