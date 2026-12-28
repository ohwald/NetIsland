import Foundation
import NetIslandKit

/// Which network breakdown lens the Dynamic Island / menu-bar Live Activity
/// shows in its bottom concentric strip (1 lens at a time to stay ≤ 160 pt).
enum LiveActivityLens: Int, CaseIterable, Codable, Hashable, Sendable {
    case routeGeo = 0
    case apps = 1
    case domains = 2
    case protocols = 3

    var next: LiveActivityLens {
        LiveActivityLens(rawValue: (rawValue + 1) % Self.allCases.count) ?? .routeGeo
    }

    /// Next lens for the current diagnostics capability: without the
    /// background sampler, Apps/Domains/Protocols have no data and stay hidden.
    func next(diagnosticsAvailable: Bool) -> LiveActivityLens {
        diagnosticsAvailable ? next : .routeGeo
    }

    static func resolve(_ lens: LiveActivityLens, diagnosticsAvailable: Bool) -> LiveActivityLens {
        diagnosticsAvailable ? lens : .routeGeo
    }
}

/// The seam between the app and the ActivityKit overlay (`ActivityKit/`),
/// compiled into the app only when the SDK supports Mac Live Activities
/// (Xcode 27.3+). Uses `NetIslandKit.LiveActivityState` directly — zero
/// ActivityKit types cross this boundary, and zero duplicate structs exist.
enum SystemIslandHook {
    /// Install the overlay. Called once at app launch.
    static var activate: (() -> Void)?
    /// Push a `LiveActivityState` and the sample count it was taken at (the
    /// graph ring's head). The count rides beside the state so it does not
    /// defeat the Equatable change-only comparison.
    static var update: ((LiveActivityState, Int) -> Void)?
    /// Tear the activity down (quit, user toggle off).
    static var deactivate: (() -> Void)?
    /// Push the current content again, changed or not. A capsule just asked
    /// for starts out empty.
    static var refresh: (() -> Void)?
    /// Bring the capsule back after a person hid it.
    static var showAgain: (() -> Void)?
    /// Ask for a capsule the system still owes now. macOS refuses a request
    /// made while the screen is locked or off, so the person coming back is
    /// the moment to try again.
    static var retryNow: (() -> Void)?
    /// The driver reports: the person hid the capsule (true) or it is back.
    static var hiddenChanged: ((Bool) -> Void)?
    /// The driver reports whether macOS lets NetIsland show a capsule.
    static var enabledChanged: ((Bool) -> Void)?

    /// True only when the macOS 27.3+ ActivityKit overlay was compiled into
    /// this binary AND installed its closures at launch. A binary built with
    /// an older SDK (`< 27.3`) keeps this `false` even when run on macOS 27.3+;
    /// the app refuses to start without it, since the capsule is its only
    /// surface.
    static var isInstalled: Bool {
        activate != nil && update != nil
    }
}
