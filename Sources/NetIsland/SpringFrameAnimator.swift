import AppKit

/// Display-link damped spring for `NSPanel.setFrame`.
///
/// AppKit's `NSAnimationContext` window-frame animations use an ease curve,
/// not a spring, and have silently no-opped on borderless nonactivating
/// panels. Integrating an Apple-style spring (`ω₀ = 2π/response`,
/// `c = 2ζω₀`) on `CADisplayLink` gives the exact pull-out feel, shares
/// `response` and `damping` with SwiftUI's content bloom, and preserves
/// velocity when retargeted mid-flight.
@MainActor
final class SpringFrameAnimator {
    private weak var panel: NSPanel?
    private var link: CADisplayLink?
    /// Safety fallback when WindowServer pauses `CADisplayLink` (display
    /// sleep, screen lock, headless CI): if no tick lands within one response
    /// window, snap cleanly to `target` so the panel never stays stuck.
    private var stallTimer: Timer?
    private var response: Double = Motion.springResponse
    private var damping: Double = Motion.springDamping
    private var position: [Double] = [0, 0, 0, 0]   // x, y, width, height
    private var velocity: [Double] = [0, 0, 0, 0]
    private var target: [Double] = [0, 0, 0, 0]
    private var lastTimestamp: CFTimeInterval = 0
    private var onFinish: (() -> Void)?

    /// True while a display-link flight is actively integrating.
    var isRunning: Bool { link != nil }

    /// Springs the panel toward `target`. Retargeting mid-flight preserves
    /// the current velocity so rapid reversals blend smoothly instead of
    /// hitting a velocity wall (Apple Fluid Interfaces §3).
    func spring(panel: NSPanel, from: NSRect, to: NSRect,
                response: Double = Motion.springResponse,
                damping: Double = Motion.springDamping,
                onFinish: @escaping () -> Void) {
        let retargeting = (link != nil) && (self.panel === panel)
        self.panel = panel
        self.response = response
        self.damping = damping
        position = [Double(from.minX), Double(from.minY),
                    Double(from.width), Double(from.height)]
        target = [Double(to.minX), Double(to.minY),
                  Double(to.width), Double(to.height)]
        if !retargeting {
            velocity = [0, 0, 0, 0]
            lastTimestamp = 0
        }
        self.onFinish = onFinish
        if link == nil {
            // macOS constructs CADisplayLink through NSScreen (the plain
            // target/selector factory is iOS-only).
            guard let screen = panel.screen ?? NSScreen.main else {
                panel.setFrame(to, display: true)
                let finish = self.onFinish
                self.onFinish = nil
                finish?()
                return
            }
            let link = screen.displayLink(target: self, selector: #selector(step(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        armStallFallback()
    }

    private func armStallFallback() {
        stallTimer?.invalidate()
        let timeout = max(response, 0.25)
        let timer = Timer(timeInterval: timeout, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishImmediately() }
        }
        RunLoop.main.add(timer, forMode: .common)
        stallTimer = timer
    }

    private func finishImmediately() {
        stallTimer?.invalidate()
        stallTimer = nil
        link?.invalidate()
        link = nil
        velocity = [0, 0, 0, 0]
        lastTimestamp = 0
        let rect = NSRect(x: target[0], y: target[1],
                          width: max(target[2], 1), height: max(target[3], 1))
        let finish = onFinish
        onFinish = nil
        panel?.setFrame(rect, display: true)
        finish?()
    }

    /// Stops any flight; the frame stays wherever integration left it.
    func stop() {
        stallTimer?.invalidate()
        stallTimer = nil
        link?.invalidate()
        link = nil
        velocity = [0, 0, 0, 0]
        lastTimestamp = 0
        onFinish = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        stallTimer?.invalidate()
        stallTimer = nil
        let dt = lastTimestamp == 0
            ? 1 / 120
            : min(max(link.targetTimestamp - lastTimestamp, 1 / 240), 1 / 30)
        lastTimestamp = link.targetTimestamp
        // Apple-style spring: ω₀ = 2π/response, c = 2ζω₀ (semi-implicit
        // Euler; stable at the clamped dt for these params).
        let omega0 = 2 * Double.pi / response
        let k = omega0 * omega0
        let c = 2 * damping * omega0
        for i in 0..<4 {
            velocity[i] += (-k * (position[i] - target[i]) - c * velocity[i]) * dt
            position[i] += velocity[i] * dt
        }
        let done = zip(position, target).allSatisfy { abs($0 - $1) < 0.5 }
            && velocity.allSatisfy { abs($0) < 4 }
        let rect: NSRect
        let finish: (() -> Void)?
        if done {
            position = target
            velocity = [0, 0, 0, 0]
            lastTimestamp = 0
            link.invalidate()
            self.link = nil
            rect = NSRect(x: target[0], y: target[1],
                          width: target[2], height: target[3])
            finish = onFinish
            onFinish = nil
        } else {
            rect = NSRect(x: position[0], y: position[1],
                          width: max(position[2], 1), height: max(position[3], 1))
            finish = nil
        }
        panel?.setFrame(rect, display: true)
        finish?()
    }
}
