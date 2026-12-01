import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import StrandDesign

/// App-wide tap feedback: a light haptic for every tap anywhere in the app (buttons, rows, cards,
/// toggles, fields), on by default and switchable in Settings ▸ Automations ▸ Haptics.
///
/// One recognizer on the window rather than a haptic in every control: SwiftUI has no global hook for
/// "a control was tapped", and per-button calls are exactly the kind of coverage that silently misses
/// whatever was added last. The recognizer only OBSERVES, and it never recognizes: it watches the touch
/// and then FAILS, so it never takes part in gesture arbitration at all. (It used to be a tap
/// recognizer that recognized alongside everything; a recognizer that succeeds can still race the
/// control's own recognizer for the same touch, a possible cause of a button needing a second press.)
/// It plays on a tap (touch down and up within 10 pt), never on a scroll, drag or swipe, and never on
/// a touch UIKit cancelled.
///
/// Controls that already play their own tap haptic do not double up: `StrandHaptic.play()` drops a
/// second light/selection tap inside ~80 ms, and this goes through the same path.
final class TapHaptics: NSObject, UIGestureRecognizerDelegate {
    static let shared = TapHaptics()

    /// The Settings switch (shared with macOS click feedback). Default ON.
    static let enabledKey = StrandHaptic.tapFeedbackKey

    static var isEnabled: Bool { StrandHaptic.tapFeedbackEnabled }

    private var installed = Set<ObjectIdentifier>()

    /// Attach to `window` once. Sheets and full-screen covers present inside the same window, so one
    /// recognizer covers them too.
    func install(on window: UIWindow) {
        let id = ObjectIdentifier(window)
        guard !installed.contains(id) else { return }
        installed.insert(id)
        let observer = TapObserver()
        observer.onTap = { if Self.isEnabled { StrandHaptic.light.play() } }
        observer.cancelsTouchesInView = false
        observer.delaysTouchesBegan = false
        observer.delaysTouchesEnded = false
        observer.delegate = self
        window.addGestureRecognizer(observer)
    }

    // Observe only: recognize together with everything, and never make another gesture wait or fail.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
        false
    }
}

/// Watches one touch and reports a tap, without ever recognizing: every path ends in `.failed`.
private final class TapObserver: UIGestureRecognizer {
    var onTap: (() -> Void)?
    private var start: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if (event.allTouches?.count ?? 0) == 1, let touch = touches.first {
            start = touch.location(in: view)
        } else {
            start = nil
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let start, let touch = touches.first else { return }
        let p = touch.location(in: view)
        if hypot(p.x - start.x, p.y - start.y) > 10 { self.start = nil }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if start != nil { onTap?() }
        start = nil
        state = .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        start = nil
        state = .failed
    }

    override func reset() {
        super.reset()
        start = nil
    }
}

/// An invisible view that hands its window to `TapHaptics` once it is in one. Placed behind the root
/// view; it draws nothing and takes no touches.
struct TapHapticsInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: InstallerView, context: Context) {}

    final class InstallerView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { TapHaptics.shared.install(on: window) }
        }
    }
}
