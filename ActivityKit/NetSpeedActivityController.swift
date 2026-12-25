@preconcurrency import ActivityKit
import Foundation

/// App-side twin of the widget extension's ActivityAttributes: the system
/// matches activities to the rendering extension by type name, and the
/// ContentState travels as Codable JSON — the two declarations must stay
/// field-identical (see ActivityKit/NetSpeedActivityWidget.swift).
///
/// Backwards compatibility: every field added beyond the original
/// `down/up/unit/offline` MUST be optional so WidgetKit can re-decode
/// archived activities from older builds without dropping the whole pill.
nonisolated struct LiveNetSpeedAttributes: ActivityAttributes {
    struct Share: Codable, Hashable {
        var label: String
        var percent: Int
    }

    struct NetworkIntel: Codable, Hashable {
        var bearer: String
        var bearerMetered: Bool
        var vpnActive: Bool
        var vpnInterface: String
        var vpnPercent: Int
        var latencyMs: Int?
        var latencyRange: String
        var latencySpike: Bool
        var activeConnections: Int
        var lens: Int
        var confirmingReset: Bool
        var sessionSince: String
        var totalDown: String
        var totalUp: String
        var graphDown: [Int]
        var graphUp: [Int]
        /// Wall-clock second of the newest sample; the conveyor phase-locks
        /// its slide to it. Optional so archived payloads re-decode.
        var sampleAt: Double?
        /// Sticky axis ceiling in KB/s, computed in the model; the panel
        /// renders with exactly this scale instead of re-deriving its own.
        var graphCeiling: Int?
        var geoShares: [Share]
        var appShares: [Share]
        var domainShares: [Share]
        var protocolShares: [Share]
    }

    struct ContentState: Codable, Hashable {
        var down: String
        var downUnit: String?
        var up: String
        var upUnit: String?
        var compactDown: String?
        var compactDownUnit: String?
        var compactUp: String?
        var compactUpUnit: String?
        var unit: String
        var minimalArrow: String?
        var minimalDigits: String?
        var minimalUnit: String?
        var offline: Bool
        var network: NetworkIntel?
    }
    var interfaceName: String
}

/// App-side driver of the system Live Activity: requests it when the user
/// enables the system island (macOS 27.3+ required), pushes each 1 Hz
/// snapshot through SystemIslandHook.update, and ends it on quit or toggle.
/// Compiled only by build.sh when the SDK supports Mac Live Activities.
@MainActor @available(macOS 27.3, *)
enum SystemIslandActivity {
    private struct ActivityBox: @unchecked Sendable {
        let activity: Activity<LiveNetSpeedAttributes>?
    }

    private nonisolated(unsafe) static var activity: Activity<LiveNetSpeedAttributes>?
    private nonisolated(unsafe) static var retryTask: Task<Void, Never>?
    private nonisolated(unsafe) static var stateWatchTask: Task<Void, Never>?
    private nonisolated(unsafe) static var desiredActive = false
    private static let retryDelays: [UInt64] = [30, 60, 120, 240, 480, 600]
    static func install() {
        SystemIslandHook.activate = { activate() }
        SystemIslandHook.update = { snapshot in update(snapshot) }
        SystemIslandHook.deactivate = { deactivate() }
    }

    private static func initialState() -> LiveNetSpeedAttributes.ContentState {
        LiveNetSpeedAttributes.ContentState(
            down: "0.0", downUnit: "KB/s",
            up: "0.0", upUnit: "KB/s",
            compactDown: "0", compactDownUnit: "K",
            compactUp: "0", compactUpUnit: "K",
            unit: "KB/s",
            minimalArrow: "↓", minimalDigits: "0", minimalUnit: "K",
            offline: false,
            network: nil
        )
    }

    private static func activate() {
        desiredActive = true
        guard activity == nil else { return }
        endStaleActivities()
        let attributes = LiveNetSpeedAttributes(interfaceName: "—")
        do {
            let created = try Activity.request(
                attributes: attributes,
                content: .init(state: initialState(), staleDate: nil)
            )
            activity = created
            watchActivityLifecycle(created)
        } catch let error as ActivityAuthorizationError {
            print("ISLAND activity request failed: \(error) — " +
                "reason: \(error.failureReason ?? "none"), " +
                "recovery: \(error.recoverySuggestion ?? "none")")
            scheduleActivationRetry()
        } catch {
            print("ISLAND activity request failed: \(error)")
            scheduleActivationRetry()
        }
    }

    /// Watches macOS's activity state stream (8 h expiry, chronod restart,
    /// sleep/wake dismissal) and re-requests automatically while active.
    private static func watchActivityLifecycle(_ act: Activity<LiveNetSpeedAttributes>) {
        stateWatchTask?.cancel()
        let box = ActivityBox(activity: act)
        let targetID = act.id
        stateWatchTask = Task { @MainActor in
            guard let tracked = box.activity else { return }
            for await state in tracked.activityStateUpdates {
                if Task.isCancelled { return }
                if state == .ended || state == .dismissed {
                    if activity?.id == targetID {
                        activity = nil
                    }
                    if desiredActive {
                        scheduleActivationRetry()
                    }
                    return
                }
            }
        }
    }

    private static func scheduleActivationRetry() {
        retryTask?.cancel()
        retryTask = Task { @MainActor in
            var attempt = 0
            while !Task.isCancelled && desiredActive {
                let delay = retryDelays[min(attempt, retryDelays.count - 1)]
                try? await Task.sleep(for: .seconds(delay))
                if Task.isCancelled || !desiredActive { return }
                guard activity == nil else { return }
                attempt += 1
                do {
                    let attributes = LiveNetSpeedAttributes(interfaceName: "—")
                    let created = try Activity.request(
                        attributes: attributes,
                        content: .init(state: initialState(), staleDate: nil)
                    )
                    activity = created
                    watchActivityLifecycle(created)
                    print("ISLAND activity request succeeded on retry \(attempt) (delay \(delay)s)")
                    return
                } catch {
                    print("ISLAND activity retry \(attempt) (delay \(delay)s) failed: \(error)")
                }
            }
        }
    }
    private static func endStaleActivities() {
        let stale = Activity<LiveNetSpeedAttributes>.activities
        print("ISLAND stale activities = \(stale.count)")
        for old in stale {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private static func update(_ snapshot: IslandCardSnapshot) {
        let box = ActivityBox(activity: activity)
        Task { @MainActor in
            guard let activity = box.activity else { return }
            let state = LiveNetSpeedAttributes.ContentState(
                down: snapshot.down,
                downUnit: snapshot.downUnit,
                up: snapshot.up,
                upUnit: snapshot.upUnit,
                compactDown: snapshot.compactDown,
                compactDownUnit: snapshot.compactDownUnit,
                compactUp: snapshot.compactUp,
                compactUpUnit: snapshot.compactUpUnit,
                unit: snapshot.downUnit,
                minimalArrow: snapshot.minimalArrow,
                minimalDigits: snapshot.minimalDigits,
                minimalUnit: snapshot.minimalUnit,
                offline: snapshot.offline,
                network: LiveNetSpeedAttributes.NetworkIntel(
                    bearer: snapshot.bearer,
                    bearerMetered: snapshot.bearerMetered,
                    vpnActive: snapshot.vpnActive,
                    vpnInterface: snapshot.vpnInterface,
                    vpnPercent: snapshot.vpnPercent,
                    latencyMs: snapshot.latencyMs,
                    latencyRange: snapshot.latencyRange,
                    latencySpike: snapshot.latencySpike,
                    activeConnections: snapshot.activeConnections,
                    lens: snapshot.lens,
                    confirmingReset: snapshot.confirmingReset,
                    sessionSince: snapshot.sessionSince,
                    totalDown: snapshot.totalDown,
                    totalUp: snapshot.totalUp,
                    graphDown: snapshot.graphDown,
                    graphUp: snapshot.graphUp,
                    // Stamped at push time: the conveyor phase-locks to it,
                    // while the change-only dedup upstream stays content-only.
                    sampleAt: Date().timeIntervalSince1970,
                    graphCeiling: snapshot.graphCeilingKB,
                    geoShares: snapshot.geoShares.map { .init(label: $0.label, percent: $0.percent) },
                    appShares: snapshot.appShares.map { .init(label: $0.label, percent: $0.percent) },
                    domainShares: snapshot.domainShares.map { .init(label: $0.label, percent: $0.percent) },
                    protocolShares: snapshot.protocolShares.map { .init(label: $0.label, percent: $0.percent) }
                )
            )
            await activity.update(
                ActivityContent(state: state, staleDate: nil)
            )
        }
    }

    private static func deactivate() {
        desiredActive = false
        retryTask?.cancel()
        retryTask = nil
        stateWatchTask?.cancel()
        stateWatchTask = nil
        let box = ActivityBox(activity: activity)
        activity = nil
        Task { @MainActor in
            if let running = box.activity {
                await running.end(nil, dismissalPolicy: .immediate)
            }
            for old in Activity<LiveNetSpeedAttributes>.activities {
                await old.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
