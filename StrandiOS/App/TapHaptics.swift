import SwiftUI
import UIKit
import StrandDesign

/// App-wide tap feedback: a light haptic for every tap anywhere in the app (buttons, rows, cards,
/// toggles, fields), on by default and switchable in Settings ▸ Automations ▸ Haptics.
///
/// One recognizer on the window rather than a haptic in every control: SwiftUI has no global hook for
/// "a control was tapped", and per-button calls are exactly the kind of coverage that silently misses
/// whatever was added last. The recognizer only OBSERVES: it never cancels or delays touches and
/// recognizes alongside every other gesture, so it cannot change what a tap does. It fires on a tap
/// (touch down and up without travelling), never on a scroll, drag or swipe.
///
/// Controls that already play their own tap haptic do not double up: `StrandHaptic.play()` drops a
/// second light/selection tap inside ~80 ms, and this goes through the same path.
final class TapHaptics: NSObject, UIGestureRecognizerDelegate {
    static let shared = TapHaptics()

    /// The Settings switch. Default ON: an unset key reads as on.
    static let enabledKey = "haptics.taps"

    static var isEnabled: Bool {
        (UserDefaults.standard.object(forKey: enabledKey) as? Bool) ?? true
    }

    private var installed = Set<ObjectIdentifier>()

    /// Attach to `window` once. Sheets and full-screen covers present inside the same window, so one
    /// recognizer covers them too.
    func install(on window: UIWindow) {
        let id = ObjectIdentifier(window)
        guard !installed.contains(id) else { return }
        installed.insert(id)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesBegan = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, Self.isEnabled else { return }
        StrandHaptic.light.play()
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
