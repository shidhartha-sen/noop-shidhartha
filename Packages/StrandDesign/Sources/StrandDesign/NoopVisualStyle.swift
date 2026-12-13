import SwiftUI

// MARK: - NOOP visual foundation
//
// These tokens describe the visual treatment used by NOOP's existing views. They deliberately
// contain no navigation, state, or domain semantics: screens keep their current hierarchy and data
// bindings, while cards, gauges, typography, and chrome share one maintainable source of truth.

public enum NoopVisualStyle {
    // Neutral, low-chroma surfaces sampled from the supplied dark-mode reference.
    // Dark canvas is the reference look's charcoal (2026-11-28), sampled from the user's screenshots.
    public static let canvas = Color(light: "#F3F4F6", dark: "#1F2023")
    public static let surface = Color(light: "#FFFFFF", dark: "#2A2C34")
    public static let surfaceTop = Color(light: "#FFFFFF", dark: "#30323B")
    public static let surfaceBottom = Color(light: "#F4F5F7", dark: "#282A31")
    public static let inset = Color(light: "#E8E9ED", dark: "#2E3037")

    public static let border = Color(light: "#D8DAE0", dark: "#373A44")
    public static let borderHighlight = Color(light: "#FFFFFF", dark: "#4B4E59")
    public static let divider = Color(light: "#E4E5E9", dark: "#383A43")

    public static let primaryText = Color(light: "#17181C", dark: "#F7F7FA")
    public static let secondaryText = Color(light: "#555861", dark: "#C3C4CA")
    public static let tertiaryText = Color(light: "#7D808A", dark: "#7D7F88")

    // The "mint" accent world keeps its name (stored preference value) but resolves to the Effort blue
    // since the 2026-11-28 UI refresh retired the teal.
    // The brand-blue accent ramp, built from the app icon's #4090E0 at one OKLCH hue (251°). Each value is
    // the step whose measured contrast fits its job: `mint` carries text and icons at >= 4.5:1 on the cards
    // and canvas of its mode, `mintMuted` is a solid selected tint that `mint` text still passes on, and
    // labels on a `mint` fill use `StrandPalette.onAccent` (white in light, near-black in dark).
    public static let mint = Color(light: "#166EBC", dark: "#4897E7")
    public static let mintDeep = Color(light: "#0C5CA0", dark: "#366697")
    public static let mintGlow = Color(light: "#6DA9E9", dark: "#9BBEE5")
    public static let mintMuted = Color(light: "#E6EFFA", dark: "#1A2D42")
    public static let mintPressed = Color(light: "#0C5CA0", dark: "#6BA3DE")

    // 2026-11-28 UI refresh (reference metric card): one flat neutral charcoal card in dark, white in
    // light, with a faint edge in both themes so the card stays distinct from the canvas (#232323 sits
    // ~1.3:1 against the charcoal dark canvas). `pillFill` lifts the range pill's capsule off any card.
    public static let cardFlat = Color(light: "#FFFFFF", dark: "#33353C")
    // The reference look's lit glass card: a vertical ramp cardTop -> cardFlat -> cardBottom plus a soft
    // inner top highlight. Light theme keeps a flat white card (the ramp collapses, no highlight).
    public static let cardTop = Color(light: "#FFFFFF", dark: "#373940")
    public static let cardBottom = Color(light: "#FFFFFF", dark: "#303238")
    public static let cardHighlight = Color(light: "#FFFFFF00", dark: "#FFFFFF17")
    public static let cardEdge = Color(light: "#0000000F", dark: "#FFFFFF14")
    /// Resting card shadow. Light only: a black shadow on the dark canvas cannot be seen, so dark
    /// cards rely on `cardEdge` alone.
    public static let cardShadow = Color(light: "#00000014", dark: "#00000000")
    public static let pillFill = Color(light: "#0000000F", dark: "#FFFFFF1A")

    // The corner-radius scale. Every rounded surface picks one of these; no literal radii in screens.
    public static let hairlineRadius: CGFloat = 2   // thin bars, tick marks
    public static let chipRadius: CGFloat = 8       // chips, badges, small swatches
    public static let tileRadius: CGFloat = 12      // tiles, buttons, panels nested in a card
    public static let pagePadding: CGFloat = 16
    public static let cardPadding: CGFloat = 16
    // Concentric with a tile nested at the card's padding: outer = inner + padding.
    public static let cardRadius: CGFloat = tileRadius + cardPadding
    public static let compactRadius: CGFloat = cardRadius
    public static let pillRadius: CGFloat = 999
    public static let itemGap: CGFloat = 12
    public static let sectionGap: CGFloat = 26
}

/// Shared card/panel treatment: one flat `cardFlat` surface on every platform (2026-11-28).
/// `tint` is accepted for source compatibility; `elevated` adds a shadow for floating surfaces.
public struct NoopPanelSurface: View {
    public var tint: Color?
    public var cornerRadius: CGFloat
    public var elevated: Bool
    public var surfaceOpacity: Double

    public init(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) {
        self.tint = tint
        self.cornerRadius = cornerRadius
        self.elevated = elevated
        self.surfaceOpacity = surfaceOpacity
    }

    public var body: some View {
        // 2026-11-28 reference look: every panel is a lit glass card, a vertical cardTop -> cardFlat ->
        // cardBottom ramp with a soft inner top highlight and the cardEdge line. `tint` is accepted but
        // ignored: cards are never tinted. An `elevated` surface (a floating chart tooltip over a card of the same fill)
        // keeps a shadow so it still reads as above what it covers.
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        shape
            .fill(LinearGradient(stops: [
                .init(color: NoopVisualStyle.cardTop, location: 0),
                .init(color: NoopVisualStyle.cardFlat, location: 0.22),
                .init(color: NoopVisualStyle.cardBottom, location: 1),
            ], startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(NoopVisualStyle.cardEdge, lineWidth: 0.8))
            .overlay(
                shape.inset(by: 0.5).stroke(
                    LinearGradient(colors: [NoopVisualStyle.cardHighlight, .clear],
                                   startPoint: .top, endPoint: .center),
                    lineWidth: 1
                )
            )
            // A resting card gets a soft light-mode shadow (`cardShadow`, clear in dark, where the edge
            // does the work); an `elevated` surface (a floating tooltip) keeps the deeper one.
            .shadow(color: elevated ? .black.opacity(0.34) : NoopVisualStyle.cardShadow,
                    radius: elevated ? 14 : 6, x: 0, y: elevated ? 6 : 2)
            .opacity(surfaceOpacity)
    }
}

/// Shared edge-to-edge chrome for sheet and split-view headers. Unlike a card it has no
/// rounded outline or elevation, but it uses the same top-lit surface ramp and divider token.
public struct NoopChromeSurface: View {
    public init() {}

    public var body: some View {
        LinearGradient(
            colors: [NoopVisualStyle.surfaceTop, NoopVisualStyle.surfaceBottom],
            startPoint: .top,
            endPoint: .bottom
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(NoopVisualStyle.divider)
                .frame(height: 0.5)
        }
    }
}

public extension View {
    func noopPanel(
        tint: Color? = nil,
        cornerRadius: CGFloat = NoopVisualStyle.cardRadius,
        elevated: Bool = false,
        surfaceOpacity: Double = 1
    ) -> some View {
        background {
            NoopPanelSurface(
                tint: tint,
                cornerRadius: cornerRadius,
                elevated: elevated,
                surfaceOpacity: surfaceOpacity
            )
        }
    }
}
