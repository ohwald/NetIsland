import Foundation

/// A snapshot of the current Wi-Fi link, sampled from CoreWLAN at the app layer.
public struct WiFiSignalInfo: Sendable, Equatable {
    public enum Band: String, Sendable, Equatable {
        case ghz2_4 = "2.4 GHz"
        case ghz5 = "5 GHz"
        case ghz6 = "6 GHz"
        case unknown = ""
    }

    public enum SignalQuality: String, Sendable, Equatable {
        case excellent, good, fair, weak
    }

    public var ssid: String?
    /// Received signal strength in dBm (negative; closer to 0 is stronger).
    public var rssi: Int
    /// Channel noise floor in dBm.
    public var noise: Int
    public var channel: Int
    public var band: Band
    public var channelWidthMHz: Int?
    public var transmitRateMbps: Double

    public init(
        ssid: String? = nil,
        rssi: Int,
        noise: Int = -95,
        channel: Int = 0,
        band: Band = .unknown,
        channelWidthMHz: Int? = nil,
        transmitRateMbps: Double = 0
    ) {
        self.ssid = ssid
        self.rssi = rssi
        self.noise = noise
        self.channel = channel
        self.band = band
        self.channelWidthMHz = channelWidthMHz
        self.transmitRateMbps = transmitRateMbps
    }

    /// Signal-to-noise ratio in dB.
    public var snr: Int { rssi - noise }

    public var quality: SignalQuality {
        if rssi >= -55 { return .excellent }
        if rssi >= -67 { return .good }
        if rssi >= -75 { return .fair }
        return .weak
    }

    /// e.g. `"Ch 149 · 5 GHz · 80 MHz"`, or `"Ch 6 · 2.4 GHz"` without width.
    public var channelSummary: String {
        var parts = ["Ch \(channel)"]
        if !band.rawValue.isEmpty { parts.append(band.rawValue) }
        if let width = channelWidthMHz { parts.append("\(width) MHz") }
        return parts.joined(separator: " · ")
    }

    /// e.g. `"866 Mbps"`, or `"1.2 Gbps"` at 1000 Mbps and above.
    public var transmitRateText: String {
        if transmitRateMbps >= 1000 {
            let gbps = transmitRateMbps / 1000
            let rounded = (gbps * 10).rounded() / 10
            let text = rounded == rounded.rounded() ? String(Int(rounded)) : String(format: "%.1f", rounded)
            return "\(text) Gbps"
        }
        return "\(Int(transmitRateMbps.rounded())) Mbps"
    }

    /// What the capsule's panel shows for this link, on two fixed lines:
    /// strength, quality and rate, then the channel. The panel is 360 pt
    /// wide and one line cannot hold it all. `quality` comes in translated:
    /// the Kit has no strings table.
    public func panelDetail(quality: String) -> String {
        "\(rssi) dBm · \(quality) · \(transmitRateText)\n\(channelSummary)"
    }
}
