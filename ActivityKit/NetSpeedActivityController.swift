@preconcurrency import ActivityKit
import Foundation
import NetIslandKit
import os

/// App-side `ActivityAttributes` using `NetIslandKit.LiveActivityState`
/// directly — zero duplicated payload structs.
nonisolated struct LiveNetSpeedAttributes: ActivityAttributes {
    typealias ContentState = LiveActivityState
    var interfaceName: String
}

/// App-side driver of the system Live Activity: requests it when the user
/// enables the system island (macOS 27.3+ required), pushes each snapshot
/// through `SystemIslandHook.update`, and ends it on quit or toggle.
/// Compiled only by `build.sh` when the SDK supports Mac Live Activities.
@MainActor @available(macOS 27.3, *)
enum SystemIslandActivity {
    private static let log = Logger(subsystem: "com.nux.netisland", category: "activity")
    private static var activity: Activity<LiveNetSpeedAttributes>?
    private static var retryTask: Task<Void, Never>?
    private static var stateWatchTask: Task<Void, Never>?
    private static var desiredActive = false
    private static let retryDelays: [UInt64] = [30, 60, 120, 240, 480, 600]
    /// Sample count of the last push. Unchanged snapshots never reach this
    /// far, so the step also counts the samples a paced-out push skipped.
    private static var lastPushedTick: Int?

    static func install() {
        SystemIslandHook.activate = { activate() }
        SystemIslandHook.update = { state, tick in update(state, tick: tick) }
        SystemIslandHook.deactivate = { deactivate() }
    }

    private static func initialState() -> LiveActivityState {
        LiveActivityState(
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
            log.error("activity request failed: \(String(describing: error), privacy: .public)")
            scheduleActivationRetry()
        } catch {
            log.error("activity request failed: \(error.localizedDescription, privacy: .public)")
            scheduleActivationRetry()
        }
    }

    /// Watches macOS's activity state stream (8 h expiry, chronod restart,
    /// sleep/wake dismissal) and re-requests automatically while active.
    private static func watchActivityLifecycle(_ act: Activity<LiveNetSpeedAttributes>) {
        stateWatchTask?.cancel()
        let targetID = act.id
        stateWatchTask = Task {
            for await state in act.activityStateUpdates {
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
        retryTask = Task {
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
                    log.info("activity request succeeded on retry \(attempt) (delay \(delay)s)")
                    return
                } catch {
                    log.error("activity retry \(attempt) (delay \(delay)s) failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
    }

    private static func endStaleActivities() {
        let stale = Activity<LiveNetSpeedAttributes>.activities
        log.debug("ending \(stale.count) stale activities")
        for old in stale {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private static func update(_ state: LiveActivityState, tick: Int) {
        let step = lastPushedTick.map { max(tick - $0, 1) } ?? 1
        lastPushedTick = tick
        var next = state
        next.network?.graphTick = tick
        next.network?.graphStep = step
        Task {
            guard let activity else { return }
            await activity.update(ActivityContent(state: next, staleDate: nil))
        }
    }

    private static func deactivate() {
        desiredActive = false
        retryTask?.cancel()
        retryTask = nil
        stateWatchTask?.cancel()
        stateWatchTask = nil
        let running = activity
        activity = nil
        Task {
            if let running {
                await running.end(nil, dismissalPolicy: .immediate)
            }
            for old in Activity<LiveNetSpeedAttributes>.activities {
                await old.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
