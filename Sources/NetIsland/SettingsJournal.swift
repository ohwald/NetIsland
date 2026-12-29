import Foundation

/// Crash safety for the self-test's Settings writes.
///
/// The self-test changes Settings values and puts them back when each block
/// ends. A run that dies first (a crash, a `pkill`) would leave its values in
/// place: a network feature switched on. So the original values are
/// journalled before the first write, and the next launch restores what the
/// finished run would have restored.
///
/// tools/selftest.sh runs a copy with a Settings domain of its own, so it has
/// nothing to restore and journals to `APP_SETTINGS_JOURNAL` instead, out of
/// the real app's folder.
enum SettingsJournal {
    private static let fileName = "selftest-restore.plist"

    static func fileURL() -> URL? {
        if let override = ProcessInfo.processInfo.environment["APP_SETTINGS_JOURNAL"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                                  in: .userDomainMask).first else { return nil }
        return base.appendingPathComponent("NetIsland", isDirectory: true)
            .appendingPathComponent(fileName)
    }

    /// Saves the current value of every key, and which keys have none.
    static func begin(keys: [String], defaults: UserDefaults = .standard) {
        var present: [String: Any] = [:]
        var absent: [String] = []
        for key in keys {
            if let value = defaults.object(forKey: key),
               PropertyListSerialization.propertyList(value, isValidFor: .binary) {
                present[key] = value
            } else {
                absent.append(key)
            }
        }
        guard let url = fileURL(),
              let data = try? PropertyListSerialization.data(fromPropertyList: ["present": present, "absent": absent],
                                                              format: .binary, options: 0) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                 withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    /// Puts the journalled values back and deletes the journal. Does nothing
    /// when there is none. Returns the keys that were restored.
    @discardableResult
    static func restore(defaults: UserDefaults = .standard) -> [String] {
        guard let url = fileURL(), let data = try? Data(contentsOf: url),
              let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let present = root["present"] as? [String: Any],
              let absent = root["absent"] as? [String] else { return [] }
        // First, so that a restore which dies half-way cannot loop forever.
        try? FileManager.default.removeItem(at: url)
        for (key, value) in present { defaults.set(value, forKey: key) }
        for key in absent { defaults.removeObject(forKey: key) }
        defaults.synchronize()
        return Array(present.keys) + absent
    }

    /// The run ended and restored everything itself: the journal is no
    /// longer needed.
    static func end() {
        if let url = fileURL() { try? FileManager.default.removeItem(at: url) }
    }
}
