import SwiftUI
import StrandDesign

// Shared pieces for the settings / devices / coach / onboarding screens (2026-12 revamp). Twins of the
// Android helpers in SettingsComponents.kt and OnboardingIllustrations.kt.

// MARK: - Sentence-case label

extension Text {
    /// A plain sentence-case label in secondary ink: the replacement for the old ALL-CAPS overline in
    /// this area's cards. No tracking, no case transform.
    func settingsLabel(_ color: Color = StrandPalette.textSecondary) -> some View {
        self.font(StrandFont.subhead)
            .foregroundStyle(color)
    }
}

// MARK: - Icon badge

/// A leading icon in a small rounded square: the symbol in its metric colour over a faint wash of the same
/// colour. The one place a settings row carries colour.
struct SettingsIconBadge: View {
    let systemName: String
    var tint: Color = StrandPalette.accent
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: NoopMetrics.chipRadius, style: .continuous)
                    .fill(tint.opacity(0.12))
            )
            .accessibilityHidden(true)
    }
}

// MARK: - Onboarding illustration

/// The motifs the onboarding illustrations draw: simple geometric shapes in palette colours, no assets.
enum OnboardingMotif {
    case strap, heart, moon, signal, done
}

/// A flat onboarding illustration: a raised disc with a hairline rim and one motif drawn over it. Colour
/// lives in the motif, never in the disc.
struct OnboardingIllustration: View {
    let motif: OnboardingMotif
    var size: CGFloat = 168

    var body: some View {
        ZStack {
            Circle().fill(StrandPalette.surfaceRaised)
            Circle().strokeBorder(StrandPalette.hairline, lineWidth: 1)
            Circle().strokeBorder(StrandPalette.hairline, lineWidth: 1)
                .frame(width: size * 0.72, height: size * 0.72)
            motifView
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var motifView: some View {
        let r = size / 2
        switch motif {
        case .strap:
            ZStack {
                Capsule()
                    .fill(StrandPalette.textTertiary.opacity(0.55))
                    .frame(width: r * 0.46, height: r * 1.36)
                RoundedRectangle(cornerRadius: r * 0.16, style: .continuous)
                    .fill(StrandPalette.textTertiary)
                    .frame(width: r * 0.74, height: r * 0.62)
                Capsule()
                    .fill(StrandPalette.accent)
                    .frame(width: r * 0.34, height: r * 0.14)
            }
        case .heart:
            ZStack {
                Image(systemName: "heart.fill")
                    .font(.system(size: r * 0.9))
                    .foregroundStyle(StrandPalette.metricRose)
                PulseTrace()
                    .stroke(StrandPalette.textTertiary,
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: r * 1.7, height: r * 0.5)
            }
        case .moon:
            ZStack {
                Image(systemName: "moon.fill")
                    .font(.system(size: r * 0.8))
                    .foregroundStyle(StrandPalette.restColor)
                Circle().fill(StrandPalette.textTertiary).frame(width: 5, height: 5)
                    .offset(x: r * 0.42, y: r * 0.30)
                Circle().fill(StrandPalette.textTertiary).frame(width: 4, height: 4)
                    .offset(x: r * 0.22, y: r * 0.52)
                Circle().fill(StrandPalette.textTertiary).frame(width: 6, height: 6)
                    .offset(x: -r * 0.40, y: -r * 0.46)
            }
        case .signal:
            Image(systemName: "dot.radiowaves.right")
                .font(.system(size: r * 0.8, weight: .semibold))
                .foregroundStyle(StrandPalette.accent)
        case .done:
            ZStack {
                Circle().fill(StrandPalette.statusPositive).frame(width: r * 0.92, height: r * 0.92)
                Image(systemName: "checkmark")
                    .font(.system(size: r * 0.4, weight: .bold))
                    .foregroundStyle(StrandPalette.surfaceBase)
            }
        }
    }
}

/// A flat heartbeat trace across the full width of its frame.
private struct PulseTrace: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let y = rect.midY
        let w = rect.width
        let h = rect.height
        p.move(to: CGPoint(x: rect.minX, y: y))
        p.addLine(to: CGPoint(x: rect.minX + w * 0.36, y: y))
        p.addLine(to: CGPoint(x: rect.minX + w * 0.43, y: y - h * 0.45))
        p.addLine(to: CGPoint(x: rect.minX + w * 0.51, y: y + h * 0.40))
        p.addLine(to: CGPoint(x: rect.minX + w * 0.57, y: y - h * 0.18))
        p.addLine(to: CGPoint(x: rect.minX + w * 0.63, y: y))
        p.addLine(to: CGPoint(x: rect.maxX, y: y))
        return p
    }
}
