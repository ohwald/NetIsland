import Foundation

/// What NetIsland makes of its capsule disappearing when it did not end the
/// capsule itself. The system does not say who removed it, so this is read
/// from the clock and from what happened before.
public enum CapsuleRemovalReading: Sendable, Equatable {
    /// At its limit: the system ended it. A new one is asked for at once.
    case expired
    /// Before its time, and not twice in a row: the system's doing (a
    /// restart, a sleep). It comes back, after the usual wait.
    case interrupted
    /// Before its time, twice in a row: a person is hiding it. It stays
    /// away until they show it again.
    case hidden
}

/// When NetIsland replaces its capsule, and how it reads the capsule going
/// away. Pure: the app feeds it times and acts on the answers, and the tests
/// pin every branch.
///
/// The system ends a Live Activity eight hours after it was asked for and
/// takes it off at once. So the capsule is replaced a quarter of an hour
/// before that: the new one is asked for first, and only when the system
/// granted it is the old one ended.
public struct LiveActivitySchedule: Sendable, Equatable {
    /// How long the system keeps a capsule before ending it.
    public var lifetime: TimeInterval
    /// The capsule is replaced this long before the system would end it.
    public var renewalLead: TimeInterval
    /// A replacement the system refused is asked for again after this long.
    public var renewalRetry: TimeInterval
    /// Two removals closer together than this, both before their time,
    /// are a person hiding the capsule.
    public var repeatWindow: TimeInterval

    public init(
        lifetime: TimeInterval, renewalLead: TimeInterval,
        renewalRetry: TimeInterval, repeatWindow: TimeInterval
    ) {
        self.lifetime = lifetime
        self.renewalLead = renewalLead
        self.renewalRetry = renewalRetry
        self.repeatWindow = repeatWindow
    }

    /// The real capsule: eight hours, replaced at 7 h 45 min, asked for
    /// again every ten minutes while the system refuses, and "twice in a
    /// row" means within half an hour.
    public static let standard = scaled(lifetime: 8 * 3600)

    /// The same proportions around another lifetime, to watch a replacement
    /// happen in a minute instead of an afternoon (`APP_ACTIVITY_LIFETIME`).
    public static func scaled(lifetime: TimeInterval) -> LiveActivitySchedule {
        LiveActivitySchedule(
            lifetime: lifetime, renewalLead: lifetime / 32,
            renewalRetry: lifetime / 48, repeatWindow: lifetime / 16)
    }

    /// The moment a capsule asked for at `startedAt` is due for replacement.
    public func renewalDue(from startedAt: Date) -> Date {
        startedAt.addingTimeInterval(lifetime - renewalLead)
    }

    /// Whether to ask for the replacement now: it is due, and the last ask
    /// was a while ago — or there was none.
    public func shouldRenew(now: Date, startedAt: Date, lastAttempt: Date?) -> Bool {
        guard now >= renewalDue(from: startedAt) else { return false }
        guard let lastAttempt else { return true }
        return now >= lastAttempt.addingTimeInterval(renewalRetry)
    }

    /// What a removal means. `previousRemoval` is when the capsule went
    /// away before its time the last time; a removal at its limit is never
    /// counted as one in a row.
    public func readRemoval(now: Date, startedAt: Date, previousRemoval: Date?) -> CapsuleRemovalReading {
        if now >= renewalDue(from: startedAt) { return .expired }
        if let previousRemoval, now < previousRemoval.addingTimeInterval(repeatWindow) { return .hidden }
        return .interrupted
    }
}

/// Remembers when the capsule last went away before its time, so that the
/// next removal can be read as "again" or not. The driver keeps one and
/// asks it to read every removal.
public struct CapsuleLossLog: Sendable, Equatable {
    public private(set) var lastEarlyRemoval: Date?

    public init() {}

    /// Reads a removal and records it. One at its limit is never "again",
    /// and clears the memory: what went before was a different capsule's
    /// story.
    public mutating func read(
        now: Date, startedAt: Date, schedule: LiveActivitySchedule
    ) -> CapsuleRemovalReading {
        let reading = schedule.readRemoval(now: now, startedAt: startedAt, previousRemoval: lastEarlyRemoval)
        lastEarlyRemoval = reading == .expired ? nil : now
        return reading
    }
}
