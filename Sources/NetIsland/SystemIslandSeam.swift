import Foundation

/// The ActivityKit overlay's activation facade — the only App-facing symbol
/// (ActivityKit/README.md step 2). The overlay files themselves compile in
/// ONLY when the build.sh probe passes (a 27.3+ SDK); this seam compiles in
/// BOTH worlds so App.swift can call it unconditionally. At RUNTIME the
/// 27.3 availability check makes it a no-op on older systems — the pill
/// appears when the OS catches up, zero changes.
#if ACTIVITYKIT_OVERLAY
@MainActor
enum NetIslandActivityOverlay {
    static func install() {
        if #available(macOS 27.3, *) {
            SystemIslandActivity.install()
        }
    }
}
#else
@MainActor
enum NetIslandActivityOverlay {
    static func install() {
        // Overlay not compiled (the build SDK predates Mac Live Activities).
    }
}
#endif
