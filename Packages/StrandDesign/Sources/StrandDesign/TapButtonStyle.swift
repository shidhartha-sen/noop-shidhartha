import SwiftUI

// MARK: - Action haptics (a tap you can feel when a press DOES something)
//
// The haptic belongs to the action, not to the touch: it plays when a button's action actually runs,
// never for a touch on text, empty space or a card that does nothing, and never for a press that
// turned into a scroll (its action does not run, so neither does the haptic). The visuals stay
// whatever style the button already had: these wrap that style and only add the haptic at the
// moment of the trigger. Gated by the "Tap feedback" setting (`StrandHaptic.tapFeedbackEnabled`).

/// Wraps a `ButtonStyle` so the button plays `StrandHaptic.actionTap()` when its action runs.
public struct ActionHapticButtonStyle<Inner: ButtonStyle>: PrimitiveButtonStyle {
    private let inner: Inner

    public init(_ inner: Inner) { self.inner = inner }

    public func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            StrandHaptic.actionTap()
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(inner)
    }
}

/// Wraps a `PrimitiveButtonStyle` (`.plain`, `.bordered`, `.borderedProminent`, `.glass`, …) the same way.
public struct ActionHapticPrimitiveButtonStyle<Inner: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    private let inner: Inner

    public init(_ inner: Inner) { self.inner = inner }

    public func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role) {
            StrandHaptic.actionTap()
            configuration.trigger()
        } label: {
            configuration.label
        }
        .buttonStyle(inner)
    }
}

public extension View {
    /// `buttonStyle(_:)`, plus a tap you can feel when the button's action runs. Use it in place of
    /// `buttonStyle` everywhere in the app, so every button that does something answers the same way.
    func tapButtonStyle<S: ButtonStyle>(_ style: S) -> some View {
        buttonStyle(ActionHapticButtonStyle(style))
    }

    /// `buttonStyle(_:)` for a primitive style, plus the action haptic.
    func tapButtonStyle<S: PrimitiveButtonStyle>(_ style: S) -> some View {
        buttonStyle(ActionHapticPrimitiveButtonStyle(style))
    }
}
