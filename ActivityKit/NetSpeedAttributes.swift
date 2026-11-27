import Foundation

/// Payload for the system Live Activity (menu bar / Dynamic Island on
/// macOS 27.3+). Shared verbatim between the app process (requests and
/// updates) and the widget extension (renders) — keep both copies in sync;
/// this file is compiled only by build.sh when the SDK supports Mac Live
/// Activities (see ActivityKit/README.md).
///
/// NOTE: the ActivityAttributes conformance lives in the extension's own
/// wrapper (ActivityKit/NetSpeedActivityWidget.swift). On the 27.2 SDK the
/// protocol is unavailable on macOS, so this plain struct compiles nowhere
/// until the 27.3 SDK is installed — by design.
public struct NetSpeedActivityAttributesPayload: Codable, Hashable, Sendable {
    public var down: String
    public var up: String
    public var unit: String
    public var offline: Bool

    public init(down: String, up: String, unit: String, offline: Bool) {
        self.down = down
        self.up = up
        self.unit = unit
        self.offline = offline
    }
}
