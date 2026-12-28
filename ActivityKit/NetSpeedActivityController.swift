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

/// App-side driver of the system Live Activity. It asks for the capsule,
/// pushes each snapshot into it, replaces it before the system's eight hours
/// end it, asks again when the system loses it — and stops asking when a
/// person hides it or switches Live Activities off. The timing and the
/// reading of a removal are `NetIslandKit.LiveActivitySchedule`, which the
/// unit tests pin; this file only acts on them.
/// Compiled only by `build.sh` when the SDK supports Mac Live Activities.
@MainActor @available(macOS 27.3, *)
enum SystemIslandActivity {
    private static let log = Logger(subsystem: "com.nux.netisland", category: "activity")
    private static var activity: Activity<LiveNetSpeedAttributes>?
    /// When the current capsule was asked for. Its replacement is due one
    /// `schedule` later.
    private static var startedAt = Date()
    private static var retryTask: Task<Void, Never>?
    private static var stateWatchTask: Task<Void, Never>?
    private static var renewalTimer: Timer?
    private static var enablementTask: Task<Void, Never>?
    private static var desiredActive = false
    /// The capsule went away before its time twice in a row. It stays away
    /// until the person shows it again in Settings.
    private static var hiddenByPerson = false
    private static var activitiesEnabled = true
    private static var lastRenewalAttempt: Date?
    /// When the capsule last went away before its time, for reading the next
    /// removal (`NetIslandKit.CapsuleLossLog`).
    private static var losses = CapsuleLossLog()
    private static let retryDelays: [UInt64] = [30, 60, 120, 240, 480, 600]
    /// How often the clock is looked at. A wall-clock check every minute
    /// catches up after a sleep, which one long sleep would not.
    private static let renewalCheck: UInt64 = 60
    /// Sample count of the last push. Unchanged snapshots never reach this
    /// far, so the step also counts the samples a paced-out push skipped.
    private static var lastPushedTick: Int?

    /// The timing. `APP_ACTIVITY_LIFETIME` names another lifetime in
    /// seconds, to watch a replacement happen in a minute instead of an
    /// afternoon.
    private static let schedule: LiveActivitySchedule = {
        let named = ProcessInfo.processInfo.environment["APP_ACTIVITY_LIFETIME"] ?? ""
        if let seconds = Double(named), seconds > 0 {
            return LiveActivitySchedule.scaled(lifetime: seconds)
        }
        return .standard
    }()

    static func install() {
        SystemIslandHook.activate = { activate() }
        SystemIslandHook.update = { state, tick in update(state, tick: tick) }
        SystemIslandHook.deactivate = { deactivate() }
        SystemIslandHook.showAgain = { showAgain() }
        SystemIslandHook.retryNow = { retryNow() }
        watchEnablement()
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
        guard activity == nil, !hiddenByPerson else { return }
        endStaleActivities()
        if let created = request() {
            adopt(created)
        } else {
            scheduleActivationRetry()
        }
    }

    /// After a person hid the capsule: it comes back, and a removal counts
    /// as the system's doing again.
    private static func showAgain() {
        hiddenByPerson = false
        losses = CapsuleLossLog()
        SystemIslandHook.hiddenChanged?(false)
        activate()
    }

    /// Asks the system for a capsule. Nil when it said no — or would have:
    /// with Live Activities off for NetIsland nothing is asked, and the
    /// enablement watch asks again when they come back on.
    private static func request() -> Activity<LiveNetSpeedAttributes>? {
        // Asked of the system itself: the watch's first report is still on
        // its way during launch.
        guard activitiesEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return nil }
        do {
            return try Activity.request(
                attributes: LiveNetSpeedAttributes(interfaceName: "—"),
                content: .init(state: initialState(), staleDate: nil)
            )
        } catch {
            logRefusal(error)
            return nil
        }
    }

    /// The case alone ("unsupportedTarget") hides the gate: on 2026-12-28 it
    /// meant "App does not exist", i.e. a build run from outside the
    /// Applications folders. The system's own sentences are logged with it.
    private static func logRefusal(_ error: Error) {
        let ns = error as NSError
        var line = "\(String(describing: error)): \(ns.localizedDescription)"
        if let reason = ns.localizedFailureReason, !ns.localizedDescription.contains(reason) {
            line += " Reason: \(reason)"
        }
        if let suggestion = ns.localizedRecoverySuggestion, !ns.localizedDescription.contains(suggestion) {
            line += " Suggestion: \(suggestion)"
        }
        log.error("activity request failed: \(line, privacy: .public)")
    }

    /// Takes a fresh capsule — asked for at launch, after a loss or as a
    /// replacement: its replacement is due one schedule from now, and the
    /// content on screen goes into it at once, since a new capsule starts
    /// out empty.
    private static func adopt(_ created: Activity<LiveNetSpeedAttributes>) {
        activity = created
        startedAt = Date()
        lastRenewalAttempt = nil
        watchActivityLifecycle(created)
        startRenewing()
        SystemIslandHook.refresh?()
    }

    /// Watches the capsule's state. When it ends or is dismissed, the clock
    /// and the last removal say whether to ask again at once, after the
    /// usual wait, or not at all (`LiveActivitySchedule.readRemoval`).
    private static func watchActivityLifecycle(_ act: Activity<LiveNetSpeedAttributes>) {
        stateWatchTask?.cancel()
        let targetID = act.id
        stateWatchTask = Task {
            for await state in act.activityStateUpdates {
                if Task.isCancelled { return }
                guard state == .ended || state == .dismissed else { continue }
                if activity?.id == targetID {
                    activity = nil
                    stopRenewing()
                    if desiredActive { capsuleWentAway() }
                }
                return
            }
        }
    }

    private static func capsuleWentAway() {
        switch losses.read(now: Date(), startedAt: startedAt, schedule: schedule) {
        case .expired:
            log.notice("the system ended the capsule at its limit; asking again at once")
            scheduleActivationRetry(after: 0)
        case .interrupted:
            log.notice("the capsule went away before its time; asking again")
            scheduleActivationRetry()
        case .hidden:
            hiddenByPerson = true
            log.notice("the capsule went away twice before its time; it stays hidden")
            SystemIslandHook.hiddenChanged?(true)
        }
    }

    /// The screen was unlocked or turned on. macOS refuses a capsule asked
    /// for while the Mac slept ("Target is not foreground"), so one still
    /// owed is asked for now instead of when the backoff gets there.
    private static func retryNow() {
        guard desiredActive, !hiddenByPerson, activitiesEnabled, activity == nil else { return }
        scheduleActivationRetry(after: 0)
    }

    /// Asks for a capsule again until the system grants one: after `delay`
    /// seconds first, then with the usual backoff.
    private static func scheduleActivationRetry(after delay: UInt64? = nil) {
        retryTask?.cancel()
        retryTask = Task {
            var attempt = 0
            var wait = delay ?? retryDelays[0]
            while !Task.isCancelled && desiredActive && !hiddenByPerson {
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                if Task.isCancelled || !desiredActive || hiddenByPerson { return }
                // With Live Activities off, nothing is asked; the enablement
                // watch starts this over when they come back on.
                guard activitiesEnabled else { return }
                guard activity == nil else { return }
                attempt += 1
                if let created = request() {
                    adopt(created)
                    log.info("activity request succeeded on retry \(attempt)")
                    return
                }
                log.error("activity retry \(attempt) failed")
                wait = retryDelays[min(attempt, retryDelays.count - 1)]
            }
        }
    }

    /// Looks at the clock every minute and replaces the capsule once its
    /// time comes, for as long as NetIsland runs. A run-loop timer, as the
    /// sampler's: with the person away (the screen locked) the system
    /// stretched a sleeping task's minute to four and five (measured
    /// 2026-12-29), while run-loop timers kept their second.
    private static func startRenewing() {
        guard renewalTimer == nil else { return }
        let timer = Timer(timeInterval: TimeInterval(renewalCheck), repeats: true) { _ in
            MainActor.assumeIsolated { renewIfDue() }
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        renewalTimer = timer
    }

    private static func stopRenewing() {
        renewalTimer?.invalidate()
        renewalTimer = nil
    }

    /// Asks for the new capsule first. Only when the system granted it does
    /// the old one end; refused, the old one simply stays until the next
    /// try.
    private static func renewIfDue() {
        guard desiredActive, !hiddenByPerson, let old = activity,
              schedule.shouldRenew(now: Date(), startedAt: startedAt, lastAttempt: lastRenewalAttempt)
        else { return }
        let age = Date().timeIntervalSince(startedAt)
        lastRenewalAttempt = Date()
        guard let created = request() else {
            log.notice("renewal refused at \(age, format: .fixed(precision: 0)) s; the capsule stays until the next try")
            return
        }
        adopt(created)
        Task { await old.end(nil, dismissalPolicy: .immediate) }
        log.notice("capsule replaced after \(age, format: .fixed(precision: 0)) s")
    }

    /// Whether macOS lets NetIsland show a capsule at all: a person can
    /// switch Live Activities off per app in System Settings. While they are
    /// off nothing is asked for; when they come back on, so does the capsule.
    private static func watchEnablement() {
        enablementTask?.cancel()
        enablementTask = Task {
            for await enabled in ActivityAuthorizationInfo().activityEnablementUpdates {
                if Task.isCancelled { return }
                let wasEnabled = activitiesEnabled
                activitiesEnabled = enabled
                SystemIslandHook.enabledChanged?(enabled)
                if enabled, !wasEnabled, desiredActive, !hiddenByPerson, activity == nil {
                    scheduleActivationRetry(after: 0)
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
        stopRenewing()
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
