import Foundation
import Testing

@testable import NetIslandKit

@Suite("WiFiSignalInfo")
struct WiFiSignalTests {
    @Test("SNR is rssi minus noise")
    func snr() {
        let info = WiFiSignalInfo(rssi: -52, noise: -92)
        #expect(info.snr == 40)
        #expect(WiFiSignalInfo(rssi: -70, noise: -95).snr == 25)
        #expect(WiFiSignalInfo(rssi: -80, noise: -85).snr == 5)
    }

    @Test("Quality thresholds")
    func quality() {
        #expect(WiFiSignalInfo(rssi: -40).quality == .excellent)
        #expect(WiFiSignalInfo(rssi: -55).quality == .excellent)
        #expect(WiFiSignalInfo(rssi: -56).quality == .good)
        #expect(WiFiSignalInfo(rssi: -67).quality == .good)
        #expect(WiFiSignalInfo(rssi: -68).quality == .fair)
        #expect(WiFiSignalInfo(rssi: -75).quality == .fair)
        #expect(WiFiSignalInfo(rssi: -76).quality == .weak)
        #expect(WiFiSignalInfo(rssi: -90).quality == .weak)
    }

    @Test("Band raw values")
    func band() {
        #expect(WiFiSignalInfo.Band.ghz2_4.rawValue == "2.4 GHz")
        #expect(WiFiSignalInfo.Band.ghz5.rawValue == "5 GHz")
        #expect(WiFiSignalInfo.Band.ghz6.rawValue == "6 GHz")
        #expect(WiFiSignalInfo.Band.unknown.rawValue == "")
    }

    @Test("Channel summary formats channel, band, and width")
    func channelSummary() {
        #expect(
            WiFiSignalInfo(rssi: -50, channel: 149, band: .ghz5, channelWidthMHz: 80).channelSummary
                == "Ch 149 · 5 GHz · 80 MHz"
        )
        #expect(
            WiFiSignalInfo(rssi: -50, channel: 6, band: .ghz2_4, channelWidthMHz: nil).channelSummary
                == "Ch 6 · 2.4 GHz"
        )
        #expect(
            WiFiSignalInfo(rssi: -50, channel: 1, band: .ghz6, channelWidthMHz: 160).channelSummary
                == "Ch 1 · 6 GHz · 160 MHz"
        )
        // Unknown band is omitted.
        #expect(
            WiFiSignalInfo(rssi: -50, channel: 36, band: .unknown, channelWidthMHz: nil).channelSummary
                == "Ch 36"
        )
    }

    @Test("Transmit rate formats Mbps and Gbps")
    func transmitRateText() {
        #expect(WiFiSignalInfo(rssi: -50, transmitRateMbps: 866).transmitRateText == "866 Mbps")
        #expect(WiFiSignalInfo(rssi: -50, transmitRateMbps: 144.4).transmitRateText == "144 Mbps")
        #expect(WiFiSignalInfo(rssi: -50, transmitRateMbps: 0).transmitRateText == "0 Mbps")
        #expect(WiFiSignalInfo(rssi: -50, transmitRateMbps: 1200).transmitRateText == "1.2 Gbps")
        #expect(WiFiSignalInfo(rssi: -50, transmitRateMbps: 1000).transmitRateText == "1 Gbps")
        #expect(WiFiSignalInfo(rssi: -50, transmitRateMbps: 2880).transmitRateText == "2.9 Gbps")
    }

    @Test("Panel detail is two lines, with one minus sign before the strength")
    func panelDetail() {
        let info = WiFiSignalInfo(rssi: -52, channel: 149, band: .ghz5, channelWidthMHz: 80, transmitRateMbps: 866)
        #expect(info.panelDetail(quality: "良好") == "-52 dBm · 良好 · 866 Mbps\nCh 149 · 5 GHz · 80 MHz")
    }

    @Test("Info is Equatable and Sendable")
    func equality() {
        let a = WiFiSignalInfo(ssid: "Home", rssi: -55, noise: -90, channel: 36, band: .ghz5, channelWidthMHz: 80, transmitRateMbps: 866)
        let b = a
        #expect(a == b)
        #expect(a != WiFiSignalInfo(ssid: "Home", rssi: -60, noise: -90, channel: 36, band: .ghz5, channelWidthMHz: 80, transmitRateMbps: 866))
    }
}
