import CoreGraphics

/// The S-033 flank-width ladder: resolved flank/pill dimensions, the
/// user's width tier preference and the notch-position preference. Pure
/// values — the app target reads UserDefaults and converts; the dodge
/// module walks the ladder in `MenuDodge.tick`.
public enum ResolvedFlankWidth: String, CaseIterable, Sendable, Equatable {
    case compact = "compact"
    case medium = "medium"
    case wide = "wide"

    /// The left/right flank cluster width at this rung.
    public var flankWidth: CGFloat {
        switch self {
        case .compact: 56
        case .medium: 84
        case .wide: 128
        }
    }

    /// The notchless-capsule width at this rung.
    public var pillWidth: CGFloat {
        switch self {
        case .compact: 148
        case .medium: 200
        case .wide: 280
        }
    }

    /// Ordering on the ladder: narrower = safer.
    public var rank: Int {
        switch self {
        case .compact: 0
        case .medium: 1
        case .wide: 2
        }
    }

    /// One rung down the ladder; nil at the bottom. Stepping down is the
    /// safe response to a collision that a wider rung cannot clear.
    public var steppedDown: ResolvedFlankWidth? {
        switch self {
        case .wide: .medium
        case .medium: .compact
        case .compact: nil
        }
    }
}

/// The user's width preference. `.auto` lets the ladder start from `.wide`
/// and step down only when space demands it; a fixed tier starts (and
/// stays) at that rung unless safety forces narrower. S-033: the resolved
/// default is `.medium`, not `.auto` — settings that predate the tier read
/// as `.medium`.
public enum FlankWidthTier: String, CaseIterable, Sendable, Equatable {
    case auto = "auto"
    case wide = "wide"
    case medium = "medium"
    case compact = "compact"

    /// Stored-string → tier. Defaults to `.medium` per the S-033 spec.
    public static func resolved(_ raw: String?) -> FlankWidthTier {
        raw.flatMap(FlankWidthTier.init(rawValue:)) ?? .medium
    }

    /// The rung a fixed tier pins; nil for `.auto` (the ladder decides).
    public var fixedTier: ResolvedFlankWidth? {
        switch self {
        case .auto: nil
        case .wide: .wide
        case .medium: .medium
        case .compact: .compact
        }
    }
}

/// Where the user wants the island relative to the notch. `.auto` decides
/// per tick from the measurements; `.straddle` pins the two-sided layout;
/// `.leftFlank` pins both clusters left of the cutout.
public enum NotchPositionPreference: String, CaseIterable, Sendable, Equatable {
    case auto = "auto"
    case straddle = "straddle"
    case leftFlank = "leftFlank"

    /// Stored-string → preference. Defaults to `.auto`.
    public static func resolved(_ raw: String?) -> NotchPositionPreference {
        raw.flatMap(NotchPositionPreference.init(rawValue:)) ?? .auto
    }
}
