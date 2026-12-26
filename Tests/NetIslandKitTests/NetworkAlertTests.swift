import Foundation
import Testing

@testable import NetIslandKit

@Suite("NetworkAlertEvaluator")
struct NetworkAlertTests {
    private let config = NetworkAlertConfig(
        notifyConnectionChange: true,
        notifyPublicIPChange: true,
        notifyVPNDrop: true
    )
    private let quiet = NetworkAlertConfig()
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func date(_ offset: TimeInterval) -> Date {
        Date(timeIntervalSince1970: 1_000_000 + offset)
    }

    // MARK: - RefreshInterval

    @Test("RefreshInterval raw values and resolution")
    func refreshInterval() {
        #expect(RefreshInterval.allCases.map(\.rawValue) == [1, 3, 5])
        #expect(RefreshInterval.oneSecond.seconds == 1)
        #expect(RefreshInterval.threeSeconds.seconds == 3)
        #expect(RefreshInterval.fiveSeconds.seconds == 5)
        #expect(RefreshInterval.resolved(3) == .threeSeconds)
        #expect(RefreshInterval.resolved(1) == .oneSecond)
        #expect(RefreshInterval.resolved(0) == .oneSecond)
        #expect(RefreshInterval.resolved(-1) == .oneSecond)
        #expect(RefreshInterval.resolved(4) == .oneSecond)
        #expect(RefreshInterval.resolved(99) == .oneSecond)
    }

    // MARK: - Config

    @Test("Config defaults and anyEnabled")
    func configDefaults() {
        #expect(NetworkAlertConfig() == NetworkAlertConfig())
        #expect(!NetworkAlertConfig().anyEnabled)
        #expect(NetworkAlertConfig(notifyConnectionChange: true).anyEnabled)
        #expect(NetworkAlertConfig(notifyPublicIPChange: true).anyEnabled)
        #expect(NetworkAlertConfig(notifyVPNDrop: true).anyEnabled)
    }

    // MARK: - Connection transitions

    @Test("Cold start is silent regardless of sample or toggles")
    func coldStartSilent() {
        var quietEvaluator = NetworkAlertEvaluator()
        #expect(quietEvaluator.evaluateConnection(satisfied: false, bearer: .offline, config: quiet, at: t0) == nil)
        #expect(quietEvaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: quiet, at: t0) == nil)

        var loudEvaluator = NetworkAlertEvaluator()
        // Cold start only records the baseline, even a drop with alerts on.
        #expect(loudEvaluator.evaluateConnection(satisfied: false, bearer: .offline, config: config, at: t0) == nil)
        // The next genuine transition after the silent baseline fires normally.
        #expect(loudEvaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: date(1)) == .reconnected(bearer: .wifi))
    }

    @Test("Disconnection and reconnection fire when enabled")
    func connectionTransitions() {
        var evaluator = NetworkAlertEvaluator()
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: t0) == nil)

        #expect(evaluator.evaluateConnection(satisfied: false, bearer: .offline, config: config, at: date(5)) == .disconnected)
        #expect(evaluator.evaluateConnection(satisfied: false, bearer: .offline, config: config, at: date(10)) == nil)
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: date(21)) == .reconnected(bearer: .wifi))
    }

    @Test("Transitions are silent when disabled, but state still advances")
    func connectionDisabledAdvancesState() {
        var evaluator = NetworkAlertEvaluator()
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: quiet, at: t0) == nil)
        // Drop while disabled: silent.
        #expect(evaluator.evaluateConnection(satisfied: false, bearer: .offline, config: quiet, at: date(5)) == nil)
        // Recovery while disabled: silent; no stale replay later.
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: quiet, at: date(10)) == nil)
        // Steady state with alerts on: still nothing.
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: date(40)) == nil)

        // Same scenario with the toggle flipped mid-offline: no stale reconnect.
        var midEvaluator = NetworkAlertEvaluator()
        #expect(midEvaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: quiet, at: t0) == nil)
        // Drop while disabled: silent, but state advances.
        #expect(midEvaluator.evaluateConnection(satisfied: false, bearer: .offline, config: quiet, at: date(5)) == nil)
        // Recovery with alerts on is a live transition, not a stale replay: it fires.
        #expect(midEvaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: date(8)) == .reconnected(bearer: .wifi))
        // Once steady again, enabling alerts never replays anything.
        #expect(midEvaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: date(60)) == nil)
    }

    @Test("Reconnection respects cooldown; disconnect does not")
    func connectionCooldown() {
        var evaluator = NetworkAlertEvaluator()
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: t0) == nil)
        #expect(evaluator.evaluateConnection(satisfied: false, bearer: .offline, config: config, at: date(2)) == .disconnected)
        // Within the 15 s cooldown: silent.
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: date(10)) == nil)
        // Flap again: drop fires immediately, reconnect inside cooldown silent.
        #expect(evaluator.evaluateConnection(satisfied: false, bearer: .offline, config: config, at: date(12)) == .disconnected)
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .wifi, config: config, at: date(20)) == nil)
        // Past cooldown: reconnect fires with the current bearer.
        #expect(evaluator.evaluateConnection(satisfied: false, bearer: .offline, config: config, at: date(24)) == .disconnected)
        #expect(evaluator.evaluateConnection(satisfied: true, bearer: .ethernet, config: config, at: date(40)) == .reconnected(bearer: .ethernet))
    }

    // MARK: - Public IP

    @Test("First IP is a silent baseline")
    func ipBaseline() {
        var evaluator = NetworkAlertEvaluator()
        #expect(evaluator.evaluatePublicIP("1.2.3.4", config: config) == nil)
        #expect(evaluator.evaluatePublicIP("1.2.3.4", config: config) == nil)
    }

    @Test("nil and empty IP never reset the baseline")
    func ipOfflineClearSilent() {
        var evaluator = NetworkAlertEvaluator()
        #expect(evaluator.evaluatePublicIP("1.2.3.4", config: config) == nil)
        #expect(evaluator.evaluatePublicIP(nil, config: config) == nil)
        #expect(evaluator.evaluatePublicIP("", config: config) == nil)
        // Back online with the same IP: no alert.
        #expect(evaluator.evaluatePublicIP("1.2.3.4", config: config) == nil)
        // Even with alerts off the whole time, then on: same IP still silent.
        #expect(evaluator.evaluatePublicIP("1.2.3.4", config: quiet) == nil)
    }

    @Test("IP change detection and baseline update")
    func ipChange() {
        var evaluator = NetworkAlertEvaluator()
        #expect(evaluator.evaluatePublicIP("1.2.3.4", config: quiet) == nil)

        // Disabled: change updates baseline silently.
        #expect(evaluator.evaluatePublicIP("5.6.7.8", config: quiet) == nil)
        #expect(evaluator.evaluatePublicIP("5.6.7.8", config: config) == nil)

        // Enabled: change fires with old → new.
        #expect(evaluator.evaluatePublicIP("9.9.9.9", config: config) == .publicIPChanged(old: "5.6.7.8", new: "9.9.9.9"))
        // No repeat for the same IP.
        #expect(evaluator.evaluatePublicIP("9.9.9.9", config: config) == nil)
        // nil offline period does not cause a false alert afterwards.
        #expect(evaluator.evaluatePublicIP(nil, config: config) == nil)
        #expect(evaluator.evaluatePublicIP("9.9.9.9", config: config) == nil)
    }

    // MARK: - VPN

    @Test("VPN drop needs two consecutive ticks before arming")
    func vpnTwoTickArming() {
        var evaluator = NetworkAlertEvaluator()
        // First tick: seen, not armed.
        #expect(evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: t0) == nil)
        // Momentary blip before the second tick: nothing.
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(1)) == nil)
        // Restart streak.
        #expect(evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(2)) == nil)
        #expect(evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(3)) == nil)
        // Armed now: a nil tick fires the drop.
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(4)) == .vpnDisconnected(interface: "utun3"))
    }

    @Test("VPN drop respects cooldown and disabled toggle")
    func vpnCooldownAndToggle() {
        var evaluator = NetworkAlertEvaluator()
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: t0)
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(1))
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(2)) == .vpnDisconnected(interface: "utun3"))

        // Re-arm and drop again inside the 30 s cooldown: silent.
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(3))
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(4))
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(5)) == nil)

        // Re-arm and drop past the cooldown: fires.
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(20))
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(21))
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(40)) == .vpnDisconnected(interface: "utun3"))

        // Disabled config: armed drop is silent.
        var quietEvaluator = NetworkAlertEvaluator()
        _ = quietEvaluator.evaluateVPN(activeInterface: "utun0", networkSatisfied: true, config: quiet, at: t0)
        _ = quietEvaluator.evaluateVPN(activeInterface: "utun0", networkSatisfied: true, config: quiet, at: date(1))
        #expect(quietEvaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: quiet, at: date(2)) == nil)
    }

    @Test("VPN interface switch is not a drop")
    func vpnSwitchNoAlert() {
        var evaluator = NetworkAlertEvaluator()
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: t0)
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(1))
        // Switch tunnels: no drop alert, streak restarts on the new interface.
        #expect(evaluator.evaluateVPN(activeInterface: "utun5", networkSatisfied: true, config: config, at: date(2)) == nil)
        // One tick on the new tunnel: not armed yet, nil is silent.
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(3)) == nil)
        // Arm on utun5, then drop: reports utun5.
        _ = evaluator.evaluateVPN(activeInterface: "utun5", networkSatisfied: true, config: config, at: date(4))
        _ = evaluator.evaluateVPN(activeInterface: "utun5", networkSatisfied: true, config: config, at: date(5))
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(6)) == .vpnDisconnected(interface: "utun5"))
    }

    @Test("VPN evaluation pauses while the network is offline")
    func vpnOfflinePause() {
        var evaluator = NetworkAlertEvaluator()
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: t0)
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(1))
        // Network drops entirely: no VPN alert, armed state cleared.
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: false, config: config, at: date(2)) == nil)
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(3)) == nil)
        // Tunnel comes back: needs two fresh ticks again.
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(4))
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(5)) == nil)
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(6))
        _ = evaluator.evaluateVPN(activeInterface: "utun3", networkSatisfied: true, config: config, at: date(7))
        #expect(evaluator.evaluateVPN(activeInterface: nil, networkSatisfied: true, config: config, at: date(8)) == .vpnDisconnected(interface: "utun3"))
    }

    @Test("Evaluator defaults and sendability surface")
    func evaluatorDefaults() {
        var evaluator = NetworkAlertEvaluator()
        #expect(evaluator.connectionCooldown == 15)
        #expect(evaluator.vpnCooldown == 30)
        #expect(evaluator.evaluatePublicIP("1.1.1.1", config: NetworkAlertConfig()) == nil)
    }
}
