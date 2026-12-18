import Foundation

/// Reference copy of the system Live Activity payload (menu bar pill +
/// expanded dropdown card on macOS 27.3+). The live declarations are the
/// app-side twin in ActivityKit/NetSpeedActivityController.swift and the
/// widget's in ActivityKit/NetSpeedActivityWidget.swift — all three must
/// stay field-identical. Compiled only by build.sh when the SDK supports
/// Mac Live Activities (see ActivityKit/README.md).
public struct NetSpeedActivityAttributesPayload: Codable, Hashable, Sendable {
    public struct Row: Codable, Hashable, Sendable {
        public var name: String
        public var badge: String
        public var ip: String
        public var down: String
        public var up: String
        public var unit: String
    }

    public var down: String
    public var up: String
    public var unit: String
    public var offline: Bool
    public var graphDown: [Int]
    public var graphUp: [Int]
    public var peak: String
    public var rows: [Row]
    public var totalDown: String
    public var totalUp: String
    public var publicIP: String
    public var region: String
    public var mac: String
    public var ipv6: String
    public var connected: Bool
}
