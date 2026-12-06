import SwiftUI
#if os(watchOS)
import WatchKit
#elseif canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Strand Haptics (the tactile sibling of the Motion tokens)
//
// One tasteful tactile vocabulary shared across the app, mirroring StrandMotion. iOS fires
// the Taptic engine; macOS is a no-op. Keep it SPARSE — confirmations and state landings
// only, never per-keystroke or per-frame. The system already honours the user's
// Settings ▸ Sounds & Haptics master switch.

public enum StrandHaptic {
    case selection   // segmented-pill / tab switch / toggle — a firm medium click
    case light       // a press tap (name kept for its call sites) — a firm medium click
    case commit      // a primary action succeeded (save workout, finish interval) — heavy
    case success     // a meaningful milestone (bond success, breathe session done)
    case warning     // a soft "not allowed / invalid"

    #if os(watchOS)
    // watchOS has no UIKit feedback generators; the Taptic engine is driven through WatchKit's
    // `WKHapticType`. Map our vocabulary onto the closest watch haptics so the breathing / interval
    // features (which depend on a real tactile cue) actually buzz on the wrist.
    private func fire() {
        let device = WKInterfaceDevice.current()
        switch self {
        case .selection: device.play(.click)
        case .light:     device.play(.click)
        case .commit:    device.play(.success)
        case .success:   device.play(.success)
        case .warning:   device.play(.failure)
        }
    }
    #elseif canImport(UIKit)
    // Generators are cheap to make; UIKit pools the engine. We don't retain selection
    // generators (tab/pill taps are bursty).
    private func fire() {
        switch self {
        // Deliberately firm: the system selection tick and the light impact read as too faint in hand,
        // so taps and selections play a medium impact and commits a heavy one.
        case .selection: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .light:     UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .commit:    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        case .success:   UINotificationFeedbackGenerator().notificationOccurred(.success)
        case .warning:   UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
    }
    #endif

    /// Fire this haptic now. No-op on macOS.
    ///
    /// A `.light` or `.selection` tap within ~80 ms of another one is dropped: a button's action haptic
    /// (`actionTap`, from `tapButtonStyle`) and a light tap its action plays itself would otherwise buzz
    /// twice for one press. Whichever comes first plays; the stronger kinds always play.
    public func play() {
        #if os(watchOS)
        fire()
        #elseif canImport(UIKit)
        if self == .light || self == .selection {
            guard StrandHaptic.claimTap() else { return }
        }
        fire()
        #endif
    }

    /// The "Tap feedback" setting: a light haptic when a button's action runs (`actionTap`, through
    /// `tapButtonStyle`). Default ON: an unset key reads as on. Android twin: `NoopPrefs.tapFeedback`.
    public static let tapFeedbackKey = "haptics.taps"

    public static var tapFeedbackEnabled: Bool {
        (UserDefaults.standard.object(forKey: tapFeedbackKey) as? Bool) ?? true
    }

    /// The tap for a press that DID something: a button's action ran. A light tap on iPhone and Watch,
    /// the Force Touch trackpad's generic tap on a Mac. Nothing when "Tap feedback" is off.
    public static func actionTap() {
        guard tapFeedbackEnabled else { return }
        #if os(macOS)
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        #else
        StrandHaptic.light.play()
        #endif
    }

    #if canImport(UIKit) && !os(watchOS)
    private static var lastTap: CFTimeInterval = 0

    /// True (and records the time) when no tap haptic played in the last ~80 ms. Called from the main
    /// thread (touch handling and view actions).
    static func claimTap() -> Bool {
        let now = CACurrentMediaTime()
        guard now - lastTap > 0.08 else { return false }
        lastTap = now
        return true
    }
    #endif
}

public extension View {
    /// Declarative haptic fired when `trigger` changes (iOS 17+ `.sensoryFeedback`; no-op
    /// below / on macOS). Use for value-driven landings: score reveal, bond success,
    /// refresh-done — anything where a state change, not a tap, is the cue.
    @ViewBuilder
    func strandHaptic<V: Equatable>(_ haptic: StrandHaptic, trigger: V) -> some View {
        #if os(iOS)
        if #available(iOS 17.0, *) {
            self.sensoryFeedback(trigger: trigger) { _, _ in haptic.sensory }
        } else { self }
        #else
        self
        #endif
    }
}

#if os(iOS)
@available(iOS 17.0, *)
private extension StrandHaptic {
    var sensory: SensoryFeedback {
        switch self {
        case .selection: return .impact(weight: .medium)
        case .light:     return .impact(weight: .medium)
        case .commit:    return .impact(weight: .heavy)
        case .success:   return .success
        case .warning:   return .warning
        }
    }
}
#endif
