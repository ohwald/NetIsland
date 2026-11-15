import CoreGraphics

/// The visible-icon chain inside macOS 27.2's menu-bar composite.
///
/// macOS 27 (Golden Gate) renders every status item — visible AND hidden —
/// inside one system-owned composite (MenuBarAgent; the per-item windows
/// the layer-25 scan needs no longer exist on 27.2). Its AX tree lists all
/// of them, but the hidden items' frames are PARKED: they stack in a pile
/// left of the overflow toggle, overlapping each other and grazing the
/// cutout, while the visible icons tile without touching (8–16 pt gaps —
/// live probe 2026-11-15, docs/research/platform.md). Two rules separate
/// the populations:
///
/// 1. drop frames intersecting the cutout zone;
/// 2. drop frames with a positive-area overlap on ANY other frame (parked
///    items stack; exact duplicates count too).
///
/// What survives is the visible run, sorted left-to-right — exactly the
/// frames `MenuDodge.Context.axIcons` expects. The overflow toggle
/// overlaps the parked pile and drops with it: a parked pile only exists
/// on crowded bars (the verdict is left-only there regardless), and on an
/// otherwise quiet bar the hug's `flank + 8` margin covers the few points
/// the toggle extends past the hug edge.
public enum MenuBarChain {
    /// Visible-icon frames from the composite's raw AX children. Both the
    /// input and the result are TOP-LEFT-origin, as AX reports them;
    /// `cutout` is the notch zone in the same space (x is shared with
    /// NSScreen coordinates — only y flips). `keep` forces frames through
    /// both rules — the overflow toggle: real, visible UI, but it overlaps
    /// the parked pile by construction, and dropping it lies to the hug's
    /// leading-gap check (the ↑ cluster rendered on top of the chevron).
    public static func visible(frames: [CGRect], cutout: CGRect,
                               keep: [CGRect] = []) -> [CGRect] {
        let candidates = frames.filter {
            $0.width > 0 && $0.height > 0 && !overlaps($0, cutout)
        }
        // Self-exclusion by INDEX, not value: CGRect compares by value, and
        // AX exposes exact duplicates of a parked item — the copies must
        // still report each other.
        var result = candidates.indices
            .filter { i in
                !candidates.indices.contains { j in
                    j != i && overlaps(candidates[j], candidates[i])
                }
            }
            .map { candidates[$0] }
        for frame in keep where frame.width > 0 && frame.height > 0
                                  && !result.contains(frame) {
            result.append(frame)
        }
        return result.sorted { $0.minX < $1.minX }
    }

    /// Positive-area intersection: bars that merely share an edge (tiled
    /// icons) stay; stacked parked items do not.
    private static func overlaps(_ a: CGRect, _ b: CGRect) -> Bool {
        min(a.maxX, b.maxX) > max(a.minX, b.minX)
            && min(a.maxY, b.maxY) > max(a.minY, b.minY)
    }
}
