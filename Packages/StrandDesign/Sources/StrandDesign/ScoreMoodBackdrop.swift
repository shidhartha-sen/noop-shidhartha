import SwiftUI

/// A score screen's mood backdrop: one flat colour washing down from the top of the screen and fading
/// into the canvas, so each score opens on its own atmosphere (Charge a cool dawn teal, Effort a warm
/// ember) instead of the shared time-of-day sky. A linear fade only: no glow, bloom or particles.
/// Twin of the Android `ScoreMoodBackdrop`.
public struct ScoreMoodBackdrop: View {
    let tint: Color
    let height: CGFloat

    public init(tint: Color, height: CGFloat = 460) {
        self.tint = tint
        self.height = height
    }

    public var body: some View {
        LinearGradient(
            stops: [
                .init(color: tint, location: 0),
                .init(color: tint.opacity(0.55), location: 0.45),
                .init(color: tint.opacity(0), location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
