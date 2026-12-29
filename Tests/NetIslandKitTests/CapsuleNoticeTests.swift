import Foundation
import Testing

@testable import NetIslandKit

@Suite("CapsuleNoticeTracker")
struct CapsuleNoticeTests {
    private let all = CapsuleNoticeConfig(recovered: true, bearerChanged: true, vpnDropped: true, wifiRenamed: true)
    private let defaults = CapsuleNoticeConfig()
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func at(_ offset: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_000_000 + offset)
    }

    private func online(_ bearer: NetworkBearer = .wifi, wifi: String? = nil,
                        tunnel: String? = nil, present: Set<String> = ["en0"]) -> CapsuleNoticeSample {
        CapsuleNoticeSample(satisfied: true, bearer: bearer, wifiName: wifi,
                            tunnel: tunnel, presentInterfaces: present)
    }

    private let offline = CapsuleNoticeSample(satisfied: false, bearer: .offline)

    // MARK: - Words

    @Test("Notice words and warning colour")
    func words() {
        #expect(CapsuleNotice.recovered.word == "Recovered")
        #expect(CapsuleNotice.bearerChanged(.ethernet).word == "Ethernet")
        #expect(CapsuleNotice.bearerChanged(.cellular5G).word == "Hotspot")
        #expect(CapsuleNotice.bearerChanged(.wifi).word == "Wi-Fi")
        #expect(CapsuleNotice.vpnDropped.word == "VPN Dropped")
        #expect(CapsuleNotice.wifiRenamed("Cafe").word == "Cafe")
        #expect(CapsuleNotice.bearerChanged(.cellular5G).isWarning)
        #expect(CapsuleNotice.vpnDropped.isWarning)
        #expect(!CapsuleNotice.recovered.isWarning)
        #expect(!CapsuleNotice.bearerChanged(.ethernet).isWarning)
        // Only a Wi-Fi name is shown as it is; the other words are keys.
        #expect(CapsuleNotice.wifiRenamed("Cafe").wordIsNetworkName)
        #expect(!CapsuleNotice.recovered.wordIsNetworkName)
        #expect(CapsuleNotice.recovered.payloadKind == "recovered")
        #expect(CapsuleNotice.bearerChanged(.wifi).payloadKind == "bearer")
        #expect(CapsuleNotice.wifiRenamed("Cafe").payloadKind == "wifi")
        #expect(CapsuleNotice.vpnDropped.payloadKind == "vpn")
    }

    @Test("Config defaults: recovery, switch and hotspot on; VPN drop and Wi-Fi name off")
    func configDefaults() {
        let c = CapsuleNoticeConfig()
        #expect(c.recovered)
        #expect(c.bearerChanged)
        #expect(!c.vpnDropped)
        #expect(!c.wifiRenamed)
    }

    // MARK: - Baseline

    @Test("The first sample is silent whatever it says")
    func coldStartSilent() {
        var tracker = CapsuleNoticeTracker()
        #expect(tracker.evaluate(offline, config: all, at: t0) == nil)
        // A baseline taken while offline: coming online is a real recovery.
        #expect(tracker.evaluate(online(.wifi), config: all, at: at(1)) == .recovered)

        var hot = CapsuleNoticeTracker()
        #expect(hot.evaluate(online(.cellular5G), config: all, at: t0) == nil)
        #expect(hot.evaluate(online(.cellular5G), config: all, at: at(1)) == nil)
    }

    @Test("Reset makes the next sample a baseline again")
    func resetRebaselines() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(.wifi), config: all, at: t0)
        _ = tracker.evaluate(online(.ethernet), config: all, at: at(1))
        tracker.reset()
        // Without the reset this would be a bearer change back to Wi-Fi.
        #expect(tracker.evaluate(online(.wifi), config: all, at: at(2)) == nil)
        #expect(tracker.evaluate(online(.ethernet), config: all, at: at(300)) == .bearerChanged(.ethernet))
    }

    @Test("Steady state never announces")
    func steadyIsSilent() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(.wifi, wifi: "Home"), config: all, at: t0)
        for second in 1...20 {
            #expect(tracker.evaluate(online(.wifi, wifi: "Home"), config: all, at: at(Double(second))) == nil)
        }
    }

    // MARK: - Connection

    @Test("Going offline is silent; coming back is a recovery")
    func offlineThenRecover() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(), config: all, at: t0)
        #expect(tracker.evaluate(offline, config: all, at: at(1)) == nil)
        #expect(tracker.evaluate(offline, config: all, at: at(2)) == nil)
        #expect(tracker.evaluate(online(), config: all, at: at(3)) == .recovered)
    }

    @Test("Recovery onto a hotspot says Hotspot, not Recovered")
    func recoverOntoHotspot() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(), config: all, at: t0)
        _ = tracker.evaluate(offline, config: all, at: at(1))
        #expect(tracker.evaluate(online(.cellular5G), config: all, at: at(2)) == .bearerChanged(.cellular5G))
    }

    @Test("Recovery respects its switch")
    func recoverySwitch() {
        var tracker = CapsuleNoticeTracker()
        var config = all
        config.recovered = false
        _ = tracker.evaluate(online(), config: config, at: t0)
        _ = tracker.evaluate(offline, config: config, at: at(1))
        // Same bearer as before the drop: nothing to announce.
        #expect(tracker.evaluate(online(), config: config, at: at(2)) == nil)
    }

    @Test("Coming back on another bearer names it, even with recovery notices off")
    func recoverOntoOtherBearer() {
        var tracker = CapsuleNoticeTracker()
        var config = all
        config.recovered = false
        _ = tracker.evaluate(online(.wifi), config: config, at: t0)
        _ = tracker.evaluate(offline, config: config, at: at(1))
        #expect(tracker.evaluate(online(.ethernet), config: config, at: at(2)) == .bearerChanged(.ethernet))
    }

    @Test("With bearer notices off, coming back is only a recovery")
    func recoverWithBearerOff() {
        var tracker = CapsuleNoticeTracker()
        var config = all
        config.bearerChanged = false
        _ = tracker.evaluate(online(.wifi), config: config, at: t0)
        _ = tracker.evaluate(offline, config: config, at: at(1))
        #expect(tracker.evaluate(online(.ethernet), config: config, at: at(2)) == .recovered)
    }

    // MARK: - Bearer

    @Test("A bearer change while online names the new bearer")
    func bearerChange() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(.wifi), config: all, at: t0)
        #expect(tracker.evaluate(online(.ethernet), config: all, at: at(60)) == .bearerChanged(.ethernet))
        #expect(tracker.evaluate(online(.cellular5G), config: all, at: at(120)) == .bearerChanged(.cellular5G))
    }

    @Test("Bearer changes respect their switch and the cooldown")
    func bearerSwitchAndCooldown() {
        var tracker = CapsuleNoticeTracker()
        var config = all
        config.bearerChanged = false
        _ = tracker.evaluate(online(.wifi), config: config, at: t0)
        #expect(tracker.evaluate(online(.ethernet), config: config, at: at(1)) == nil)

        // A flapping link inside 15 s announces once, then stays quiet —
        // and the state still follows the link, so nothing replays later.
        var flapping = CapsuleNoticeTracker()
        _ = flapping.evaluate(online(.wifi), config: all, at: t0)
        #expect(flapping.evaluate(online(.ethernet), config: all, at: at(10)) == .bearerChanged(.ethernet))
        #expect(flapping.evaluate(online(.wifi), config: all, at: at(12)) == nil)
        #expect(flapping.evaluate(online(.ethernet), config: all, at: at(14)) == nil)
        #expect(flapping.evaluate(online(.ethernet), config: all, at: at(20)) == nil)
        #expect(flapping.evaluate(online(.wifi), config: all, at: at(26)) == .bearerChanged(.wifi))
    }

    @Test("A bearer that changes while offline is announced once, as the new bearer")
    func bearerChangeWhileOffline() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(.wifi), config: all, at: t0)
        _ = tracker.evaluate(offline, config: all, at: at(1))
        // Two transitions at once (online + Ethernet) yield one notice.
        #expect(tracker.evaluate(online(.ethernet), config: all, at: at(2)) == .bearerChanged(.ethernet))
        #expect(tracker.evaluate(online(.ethernet), config: all, at: at(3)) == nil)
    }

    // MARK: - Wi-Fi name

    @Test("A Wi-Fi name change carries the new name")
    func wifiRename() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(.wifi, wifi: "Home"), config: all, at: t0)
        #expect(tracker.evaluate(online(.wifi, wifi: "Cafe"), config: all, at: at(1)) == .wifiRenamed("Cafe"))
    }

    @Test("Wi-Fi rename is off by default")
    func wifiRenameDefaultOff() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(.wifi, wifi: "Home"), config: defaults, at: t0)
        #expect(tracker.evaluate(online(.wifi, wifi: "Cafe"), config: defaults, at: at(1)) == nil)
    }

    @Test("An unknown Wi-Fi name is not a change, and off Wi-Fi nothing is compared")
    func wifiUnknownIsNotAChange() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(.wifi, wifi: nil), config: all, at: t0)
        #expect(tracker.evaluate(online(.wifi, wifi: "Home"), config: all, at: at(1)) == nil)
        #expect(tracker.evaluate(online(.wifi, wifi: nil), config: all, at: at(2)) == nil)
        #expect(tracker.evaluate(online(.wifi, wifi: "Home"), config: all, at: at(3)) == nil)
        // The first name after a rename the tracker could not see is not news either:
        // leaving Wi-Fi drops the name, coming back reads the same name.
        #expect(tracker.evaluate(online(.ethernet), config: all, at: at(200)) == .bearerChanged(.ethernet))
        #expect(tracker.evaluate(online(.wifi, wifi: "Other"), config: all, at: at(400)) != .recovered)
        // The first name read after coming back to Wi-Fi is not news either.
        #expect(tracker.evaluate(online(.wifi, wifi: "Third"), config: all, at: at(401)) == .wifiRenamed("Third"))
    }

    @Test("A Wi-Fi rename yields to a bearer change in the same tick")
    func wifiRenameYields() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(.wifi, wifi: "Home"), config: all, at: t0)
        // Not on Wi-Fi any more: no name comparison at all.
        #expect(tracker.evaluate(online(.ethernet, wifi: "Other"), config: all, at: at(1)) == .bearerChanged(.ethernet))
    }

    // MARK: - VPN

    @Test("A tunnel needs two ticks before its loss counts")
    func vpnArmsAfterTwoTicks() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(), config: all, at: t0)
        #expect(tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(1)) == nil)
        #expect(tracker.evaluate(online(present: ["en0"]), config: all, at: at(2)) == nil)

        var armed = CapsuleNoticeTracker()
        _ = armed.evaluate(online(), config: all, at: t0)
        _ = armed.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(1))
        _ = armed.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(2))
        #expect(armed.evaluate(online(present: ["en0"]), config: all, at: at(3)) == .vpnDropped)
    }

    @Test("A tunnel that goes idle but still exists is not a drop")
    func vpnIdleIsNotADrop() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(), config: all, at: t0)
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(1))
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(2))
        // Traffic stops: the split tracker reports no tunnel, the interface stays.
        #expect(tracker.evaluate(online(tunnel: nil, present: ["en0", "utun5"]), config: all, at: at(3)) == nil)
        // Idle for an hour, then the interface finally goes: that is the drop.
        #expect(tracker.evaluate(online(tunnel: nil, present: ["en0", "utun5"]), config: all, at: at(3600)) == nil)
        #expect(tracker.evaluate(online(tunnel: nil, present: ["en0"]), config: all, at: at(3601)) == .vpnDropped)
    }

    @Test("A reported tunnel that is no longer in the interface list is a drop")
    func vpnGoneFromListIsADrop() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(), config: all, at: t0)
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(1))
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(2))
        // The split tracker still names utun5, but the interface is gone.
        #expect(tracker.evaluate(online(tunnel: "utun5", present: ["en0"]), config: all, at: at(3)) == .vpnDropped)
    }

    @Test("A tunnel reported once and then gone was never armed")
    func vpnOneTickIsNotArmed() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(), config: all, at: t0)
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(1))
        #expect(tracker.evaluate(online(present: ["en0"]), config: all, at: at(2)) == nil)
    }

    @Test("Switching tunnels is not a drop")
    func vpnSwitchIsNotADrop() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(), config: all, at: t0)
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(1))
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(2))
        #expect(tracker.evaluate(online(tunnel: "utun6", present: ["en0", "utun6"]), config: all, at: at(3)) == nil)
        #expect(tracker.evaluate(online(tunnel: "utun6", present: ["en0", "utun6"]), config: all, at: at(4)) == nil)
    }

    @Test("Going offline disarms the VPN without a notice")
    func vpnDisarmsOffline() {
        var tracker = CapsuleNoticeTracker()
        _ = tracker.evaluate(online(), config: all, at: t0)
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(1))
        _ = tracker.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: all, at: at(2))
        #expect(tracker.evaluate(offline, config: all, at: at(3)) == nil)
        // Back online without the tunnel: the network change covers it.
        #expect(tracker.evaluate(online(), config: all, at: at(4)) == .recovered)
    }

    @Test("VPN drop is off by default and respects its cooldown")
    func vpnSwitchAndCooldown() {
        var quiet = CapsuleNoticeTracker()
        _ = quiet.evaluate(online(), config: defaults, at: t0)
        _ = quiet.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: defaults, at: at(1))
        _ = quiet.evaluate(online(tunnel: "utun5", present: ["en0", "utun5"]), config: defaults, at: at(2))
        #expect(quiet.evaluate(online(), config: defaults, at: at(3)) == nil)

        var flapping = CapsuleNoticeTracker()
        _ = flapping.evaluate(online(), config: all, at: t0)
        for (second, tunnel) in [(1, "utun5"), (2, "utun5")] {
            _ = flapping.evaluate(online(tunnel: tunnel, present: ["en0", "utun5"]), config: all, at: at(Double(second)))
        }
        #expect(flapping.evaluate(online(), config: all, at: at(3)) == .vpnDropped)
        for (second, tunnel) in [(4, "utun5"), (5, "utun5")] {
            _ = flapping.evaluate(online(tunnel: tunnel, present: ["en0", "utun5"]), config: all, at: at(Double(second)))
        }
        #expect(flapping.evaluate(online(), config: all, at: at(6)) == nil)
        for (second, tunnel) in [(40, "utun5"), (41, "utun5")] {
            _ = flapping.evaluate(online(tunnel: tunnel, present: ["en0", "utun5"]), config: all, at: at(Double(second)))
        }
        #expect(flapping.evaluate(online(), config: all, at: at(42)) == .vpnDropped)
    }
}
