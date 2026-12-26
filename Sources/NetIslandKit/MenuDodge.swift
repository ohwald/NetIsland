import CoreGraphics
import Foundation

/// The dodge decision module: turns raw menu-bar measurements into a plan
/// for the island panel. Two halves behind one type —
///
/// - measurement (`extents`): how far the status-item run occupies the menu
///   bar beside the notch, from layer-25 windows;
/// - cadence (`tick`): the full per-tick pipeline — coordinate flip, AX ×
///   legacy merge, layout decision and the two-confirmation debounce — that
///   used to live inline in the controller, where the S-030 drift was
///   untestable.
///
/// The module holds the debounce state; the caller feeds ticks (its timer,
/// its AX adapter) and applies the returned plan. Ineligible ticks freeze
/// that state exactly like the controller's guard always did.
public struct MenuDodge {
    /// Everything one tick needs, all plain values. The notch edges, band
    /// height and screen frame come from `geometry` (so they cannot disagree
    /// with it); `axIcons` and `legacyWindows` are raw TOP-LEFT-origin
    /// frames exactly as AX and CGWindowBounds report them — the flip
    /// happens inside.
    public struct Context {
        /// False when the controller's guard fails (card open, pill mode,
        /// dodge setting off): the tick returns `.hold` without touching
        /// the debounce state, and the caller can skip the AX read.
        public var eligible: Bool
        public var geometry: NotchGeometry
        /// Global top of the PRIMARY display in bottom-left coords
        /// (`NSScreen.screens.first?.frame.maxY`), the flip reference.
        public var primaryHeight: CGFloat
        /// The island panel's own window number, excluded from the scan.
        public var ownWindow: Int?
        /// AX frames of visible status icons (top-left origin).
        public var axIcons: [CGRect]
        /// On-screen windows from `WindowList` (top-left origin).
        public var legacyWindows: [WindowList.Entry]
        /// The collapsed island's slot width (the model's region slot) — the
        /// left-flank guard needs it to place the island's left edge.
        public var slot: CGFloat
        /// Global x where the frontmost app's menu run ends (top-left-origin
        /// space, x shared with NSScreen), or nil when unreadable — nil
        /// fails OPEN: no left constraint (S-034).
        public var menuRunEnd: CGFloat?
        /// Minimum gap between the menu run's end and the island's left edge.
        public var menuClearance: CGFloat
        /// Split source (S-036): the rows cannot straddle the cutout — the
        /// layout is forced left-only regardless of the right-side fit.
        public var forceLeftOnly: Bool
        /// Where the user wants the island (S-033): `.auto` decides from the
        /// measurements, `.leftFlank` pins both clusters left of the cutout.
        public var positionPreference: NotchPositionPreference = .auto
        /// The flank-width tier (S-033): `.auto` starts the ladder at `.wide`
        /// and steps down only when space demands; a fixed tier starts there.
        public var widthPreference: FlankWidthTier = .medium

        public init(eligible: Bool, geometry: NotchGeometry, primaryHeight: CGFloat,
                    ownWindow: Int?, axIcons: [CGRect], legacyWindows: [WindowList.Entry],
                    slot: CGFloat = 0, menuRunEnd: CGFloat? = nil,
                    menuClearance: CGFloat = 16, forceLeftOnly: Bool = false,
                    positionPreference: NotchPositionPreference = .auto,
                    widthPreference: FlankWidthTier = .medium) {
            self.positionPreference = positionPreference
            self.widthPreference = widthPreference
            self.eligible = eligible
            self.geometry = geometry
            self.primaryHeight = primaryHeight
            self.ownWindow = ownWindow
            self.axIcons = axIcons
            self.legacyWindows = legacyWindows
            self.slot = slot
            self.menuRunEnd = menuRunEnd
            self.menuClearance = menuClearance
            self.forceLeftOnly = forceLeftOnly
        }
    }

    /// What the caller should do after a tick. `.apply` hands over the
    /// engaged layout decision (including the resolved flank width the
    /// caller must render with, S-033); `.hold` means keep the current frame.
    public enum Plan: Equatable {
        case apply(dodge: CGFloat, leftOnly: Bool, width: ResolvedFlankWidth)
        /// The frontmost app's menu run overlaps the island's left flank:
        /// the speeds yield entirely (S-034) — engaged immediately like the
        /// safe left-only state, re-shown through the normal debounce.
        case suppress
        case hold
    }

    /// The debounce state machine: entering left-only — or narrowing the
    /// width below the last applied rung — is immediate (safe); widening,
    /// or entering a two-sided layout, requires two consecutive identical
    /// measurements (the AX read occasionally returns partial frames that
    /// must not un-protect the icons).
    private var pendingLayout: (dodge: CGFloat, leftOnly: Bool, width: ResolvedFlankWidth)?
    private var pendingLayoutCount = 0
    /// The last plan actually handed to the caller (`nil` after `.suppress`
    /// or before the first apply): the "narrowing engages immediately" rule
    /// (S-033) measures against it.
    private var lastApplied: (dodge: CGFloat, leftOnly: Bool, width: ResolvedFlankWidth)?

    public init() {}

    /// A copy of `base` re-measured at a ladder rung: same screen, areas
    /// and clearances, only the flank width (and the matching pill width)
    /// change — every downstream frame (island, dodge, clearance checks)
    /// then computes at that rung.
    private static func geometry(_ base: NotchGeometry,
                                 for width: ResolvedFlankWidth) -> NotchGeometry {
        var geo = base
        geo.metrics.flank = width.flankWidth
        geo.metrics.pillWidth = width.pillWidth
        return geo
    }

    /// The ladder rungs to try, preferred first (S-033). `.auto` and a
    /// `.wide` pin both start at the top; narrower pins truncate the ladder.
    private static func ladder(_ preference: FlankWidthTier) -> [ResolvedFlankWidth] {
        switch preference {
        case .auto, .wide: [.wide, .medium, .compact]
        case .medium: [.medium, .compact]
        case .compact: [.compact]
        }
    }

    /// The left-flank guard (S-034) at a candidate frame: the frontmost
    /// app's menu run must clear the island's left edge by `menuClearance`.
    /// An unreadable run fails OPEN; a nil frame (no usable notch) also
    /// fails open — the caller already guarded the geometry.
    private static func clearsMenus(_ context: Context, frame: CGRect?) -> Bool {
        guard let menuEnd = context.menuRunEnd else { return true }
        guard let frame else { return true }
        return menuEnd + context.menuClearance <= frame.minX
    }

    /// One cadence step. Bit-for-bit port of the controller's
    /// `refreshDodge` body: the coordinate flip (FIXLOG: the naive numeric
    /// intersect only worked while the notch screen was topmost — an
    /// external primary broke it), the AX × legacy merge, the layout
    /// decision and the debounce.
    public mutating func tick(_ context: Context) -> Plan {
        guard context.eligible,
              let left = context.geometry.leftArea,
              let right = context.geometry.rightArea else { return .hold }
        let notchRight = right.minX

        // AX and CGWindowList frames are TOP-LEFT-origin; NSScreen frames
        // are BOTTOM-left-origin. Convert before any geometry.
        let primaryHeight = context.primaryHeight
        func flipped(_ f: CGRect) -> CGRect {
            CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        }
        // AX frames (macOS 27 composites icons inside the menu-bar window):
        // count only icons ON THIS SCREEN, right of the notch. Track both
        // the run's extent and its leading gap (first icon's distance from
        // the cutout).
        var occupied: CGFloat = 0
        var leadingGap = CGFloat.greatestFiniteMagnitude
        for axFrame in context.axIcons {
            let frame = flipped(axFrame)
            guard frame.minX > notchRight,
                  context.geometry.screenFrame.intersects(frame) else { continue }
            occupied = max(occupied, frame.maxX - notchRight)
            leadingGap = min(leadingGap, frame.minX - notchRight)
        }
        // Older builds expose status items as separate layer-25 windows.
        let legacy = MenuDodge.extents(notchLeft: left.maxX, notchRight: notchRight,
                                       screenFrame: context.geometry.screenFrame,
                                       bandHeight: context.geometry.topInset,
                                       windows: context.legacyWindows.map {
                                           (frame: flipped($0.frame), layer: $0.layer, number: $0.number)
                                       },
                                       excluding: context.ownWindow).right
        occupied = max(occupied, legacy)

        // The S-033 safety ladder. Priority order:
        // 1. The preferred position at the preferred width (for `.auto`,
        //    the widest rung), checking right-side fit (straddle) AND left
        //    menu clearance;
        // 2. the SAME position stepping the width down (a narrower rung
        //    fixes a left-menu collision — left-only reaches further LEFT,
        //    never less far, so it cannot clear a left-menu overlap);
        // 3. only then the other position (left-only at dodge 0), preferred
        //    width down to compact, again checking left clearance;
        // 4. every rung blocked → `.suppress` (safe state, resets debounce).
        let candidates = MenuDodge.ladder(context.widthPreference)
        // Split source (S-036) and the pinned left-flank preference skip
        // the straddle rungs entirely.
        let straddleAllowed = !context.forceLeftOnly
            && context.positionPreference != .leftFlank
        var chosen: (dodge: CGFloat, leftOnly: Bool, width: ResolvedFlankWidth)?
        if straddleAllowed {
            for width in candidates {
                let geo = MenuDodge.geometry(context.geometry, for: width)
                let decision = geo.layoutDecision(
                    occupied: occupied, leadingGap: leadingGap, notchRight: notchRight)
                guard !decision.leftOnly,
                      MenuDodge.clearsMenus(context,
                          frame: geo.islandFrame(slot: context.slot,
                                                 dodge: decision.dodge,
                                                 leftOnly: false)) else { continue }
                chosen = (decision.dodge, false, width)
                break
            }
        }
        if chosen == nil {
            // The safe fallback: both clusters left of the cutout, dodge 0.
            // NOTE left-only puts BOTH flanks on the left, reaching further
            // left than straddling — it cannot fix a left-menu collision;
            // only a narrower rung can.
            for width in candidates {
                let geo = MenuDodge.geometry(context.geometry, for: width)
                if MenuDodge.clearsMenus(context,
                        frame: geo.islandFrame(slot: context.slot,
                                               dodge: 0, leftOnly: true)) {
                    chosen = (0, true, width)
                    break
                }
            }
        }
        guard let effective = chosen else {
            // Safe state: the flanks yield entirely; re-showing goes
            // through the normal debounce (lastApplied resets with it).
            pendingLayout = nil
            pendingLayoutCount = 0
            lastApplied = nil
            return .suppress
        }
        // Two-confirmation debounce (S-030 / S-033): entering left-only or
        // NARROWING the width engages immediately (both shrink the island's
        // reach — safe). Widening, or entering/leaving the two-sided
        // layout, needs two consecutive identical measurements.
        let safe = effective.leftOnly
            || (lastApplied != nil && effective.width.rank < lastApplied!.width.rank)
        if safe {
            pendingLayout = nil
            pendingLayoutCount = 0
            lastApplied = effective
            return .apply(dodge: effective.dodge, leftOnly: effective.leftOnly,
                          width: effective.width)
        } else if let pending = pendingLayout, pending == effective {
            pendingLayoutCount += 1
            if pendingLayoutCount >= 2 {
                pendingLayout = nil
                pendingLayoutCount = 0
                lastApplied = effective
                return .apply(dodge: effective.dodge, leftOnly: effective.leftOnly,
                              width: effective.width)
            }
            return .hold
        } else {
            pendingLayout = effective
            pendingLayoutCount = 1
            return .hold
        }
    }

    /// Occupied extent measured outward from each notch edge (points).
    /// Only status-window-layer (25) icon-sized windows that INTERSECT the
    /// notch screen's frame count — icons on OTHER displays are irrelevant.
    /// The full-width menu-bar backdrop and our own panel are excluded
    /// (pass the panel's window number to exclude it).
    public static func extents(notchLeft: CGFloat, notchRight: CGFloat,
                               screenFrame: CGRect, bandHeight: CGFloat,
                               windows: [(frame: CGRect, layer: Int, number: Int)],
                               excluding ownWindow: Int?) -> (left: CGFloat, right: CGFloat) {
        var right: CGFloat = 0
        var left: CGFloat = 0
        for window in windows {
            guard window.layer == 25, window.number != (ownWindow ?? -1) else { continue }
            let frame = window.frame
            // Icon-sized windows on THIS screen. The full-width menu-bar
            // backdrop fails the width check.
            guard frame.height <= bandHeight + 4, frame.width <= 300,
                  screenFrame.intersects(frame) else { continue }
            // Right side: status items live right of the notch and grow
            // rightward. Scan a corridor of 400 pt.
            if frame.maxX > notchRight, frame.minX < notchRight + 400 {
                right = max(right, frame.maxX - notchRight)
            }
            // Left side: app-menu territory. Status items here are rare
            // (rare utilities); measure to the window's near edge.
            if frame.minX < notchLeft, frame.maxX > notchLeft - 400 {
                left = max(left, notchLeft - frame.maxX)
            }
        }
        return (left, right)
    }
}
