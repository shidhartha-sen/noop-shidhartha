#if os(iOS)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The Coach chat list's swipe, as a UIKit pan recognizer rather than a SwiftUI `DragGesture`.
///
/// This is the established UIKit pattern for a sidebar swipe that must live alongside a vertical
/// scroll view and buttons. A SwiftUI drag runs *beside* the scroll view's pan, cannot cancel a
/// button's touch once it takes over, and is cancelled by the scroll view mid-swipe, which is the
/// stutter and the half-registered taps. A UIKit recognizer takes part in UIKit's own gesture
/// arbitration instead:
/// - it fails within 6 pt of a mostly vertical move, so the conversation scrolls with no lag, and
///   the scroll view waits for that (`shouldBeRequiredToFailBy`);
/// - it begins only on a clearly horizontal move in the drawer's direction (right to open, left to
///   close), from anywhere on the screen, and once it begins UIKit cancels the touch under it, so a
///   swipe never also presses a button, and a tap (no movement) never begins it at all;
/// - it never receives touches on text fields, sliders and switches, or in a row that scrolls
///   sideways (the chips and the starter cards).
///
/// It reports the finger's travel and velocity; `CoachView` turns those into the drawer's offset and
/// decides where it settles. The probe view itself draws nothing and takes no touches: it only finds
/// the screen's host view to hang the recognizer on, and limits it to touches inside its own frame.
struct CoachDrawerPan: UIViewRepresentable {
    var isOpen: Bool
    /// The travel in the drawer's direction so far (positive = towards opening), every frame.
    var onChanged: (CGFloat) -> Void
    /// The final travel and velocity (pt/s) in the drawer's direction, when the finger lifts.
    var onEnded: (_ translation: CGFloat, _ velocity: CGFloat) -> Void
    /// UIKit cancelled the swipe (a second finger, a system gesture): settle back where it was.
    var onCancelled: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: ProbeView, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ uiView: ProbeView, coordinator: Coordinator) {
        coordinator.detach()
    }

    /// Hangs the recognizer on the topmost view below the window, so it sees touches over the whole
    /// screen (this probe sits behind the content and never receives one itself).
    final class ProbeView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let coordinator else { return }
            if window == nil {
                coordinator.detach()
            } else {
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.window != nil else { return }
                    coordinator.attach(probe: self)
                }
            }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: CoachDrawerPan
        weak var probe: UIView?
        private weak var host: UIView?
        private lazy var pan: EarlyFailPan = {
            let pan = EarlyFailPan(target: self, action: #selector(handle(_:)))
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = true
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.delegate = self
            return pan
        }()

        /// Mostly vertical, or backwards, this far in: not a drawer swipe.
        static let earlyFailDistance: CGFloat = 6
        /// Travel in the drawer's direction before the swipe begins.
        static let beginDistance: CGFloat = 8
        /// How much more horizontal than vertical the move must be.
        static let horizontalRatio: CGFloat = 1.6

        init(_ parent: CoachDrawerPan) { self.parent = parent }

        func attach(probe: UIView) {
            self.probe = probe
            var top: UIView = probe
            while let superview = top.superview, !(superview is UIWindow) { top = superview }
            guard top !== host else { return }
            host?.removeGestureRecognizer(pan)
            top.addGestureRecognizer(pan)
            host = top
        }

        func detach() {
            host?.removeGestureRecognizer(pan)
            host = nil
        }

        /// The drawer's direction: right while it is shut, left while it is open.
        private var sign: CGFloat { parent.isOpen ? -1 : 1 }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            let inward = pan.translation(in: pan.view).x * sign
            switch pan.state {
            case .began, .changed:
                parent.onChanged(max(0, inward))
            case .ended:
                parent.onEnded(max(0, inward), pan.velocity(in: pan.view).x * sign)
            case .cancelled, .failed:
                parent.onCancelled()
            default:
                break
            }
        }

        // MARK: Delegate

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let probe, probe.window != nil,
                  probe.bounds.contains(touch.location(in: probe)) else { return false }
            pan.startPoint = touch.location(in: probe)
            pan.direction = sign
            var view = touch.view
            while let v = view, v !== host {
                if v is UITextField || v is UISlider || v is UISwitch { return false }
                if let text = v as? UITextView, text.isEditable || text.selectedRange.length > 0 { return false }
                if let scroll = v as? UIScrollView, Self.scrollsSideways(scroll) || scroll.isDecelerating {
                    return false
                }
                view = v.superview
            }
            return true
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let t = pan.translation(in: pan.view)
            let inward = t.x * sign
            return inward >= Self.beginDistance && inward >= abs(t.y) * Self.horizontalRatio
        }

        /// A vertical scroll view waits for this swipe to fail, which it does within 6 pt of a
        /// vertical move, so scrolling starts at once and a sideways swipe never nudges the list.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return !Self.scrollsSideways(scroll) && !(scroll is UITextView)
        }

        /// The system's own edge swipes win.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
            other is UIScreenEdgePanGestureRecognizer
        }

        static func scrollsSideways(_ scroll: UIScrollView) -> Bool {
            let overflow = scroll.contentSize.width + scroll.adjustedContentInset.left
                + scroll.adjustedContentInset.right - scroll.bounds.width
            return scroll.alwaysBounceHorizontal || overflow > 1
        }
    }

    /// A pan that gives up early: within 6 pt of a mostly vertical (or backwards) move it fails, so it
    /// never holds up a scroll view that is waiting on it.
    final class EarlyFailPan: UIPanGestureRecognizer {
        var startPoint: CGPoint = .zero
        var direction: CGFloat = 1

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            if touches.count > 1 || (event.allTouches?.count ?? 1) > 1 { state = .failed }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesMoved(touches, with: event)
            guard state == .possible, let touch = touches.first, let view else { return }
            let p = touch.location(in: view)
            let start = view.convert(startPoint, from: (delegate as? Coordinator)?.probe)
            let inward = (p.x - start.x) * direction
            let dy = abs(p.y - start.y)
            let limit = Coordinator.earlyFailDistance
            if inward <= -limit || (dy >= limit && inward < dy * Coordinator.horizontalRatio) {
                state = .failed
            }
        }
    }
}
#endif
