#if os(macOS)
import AppKit
import StrandDesign

/// The Mac side of the app-wide "Tap feedback" setting: a light haptic on a Force Touch trackpad for
/// every click in NOOP's windows (iOS twin: `TapHaptics`). A local event monitor only OBSERVES the
/// clicks, returning each event unchanged, so it cannot alter what a click does. A press that travels
/// (a drag, a scroll-bar pull, a window move) is not a click and gets nothing. Macs without a Force
/// Touch trackpad, or a mouse, simply feel nothing; the system decides.
enum ClickHaptics {
    private static var monitor: Any?
    private static var downAt: NSPoint = .zero

    /// Start observing. Idempotent; call once at launch.
    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) { event in
            if event.type == .leftMouseDown {
                downAt = event.locationInWindow
            } else if StrandHaptic.tapFeedbackEnabled {
                let p = event.locationInWindow
                if abs(p.x - downAt.x) < 4 && abs(p.y - downAt.y) < 4 {
                    NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                }
            }
            return event
        }
    }
}
#endif
