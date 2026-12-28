import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

// MARK: - Strand Typography (§9.2)
//
// SF Pro, the plain system face, at Apple's own text-style sizes: Large Title 34, Title 2 22, Headline
// 17 semibold, Body 17, Subheadline 15, Footnote 13, Caption 12. Android's NoopType carries the same sizes
// in sp, so a screen reads at one scale on both platforms. Named text styles keep Dynamic Type scaling;
// tabular digits keep live metrics stable. SF Mono remains reserved for logs.
//
// All numeric styles use `.monospacedDigit()` so live values don't reflow.

public enum StrandFont {

    // MARK: Family

    private static func systemFace(_ size: CGFloat, weight: Font.Weight) -> Font {
        .system(size: size, weight: weight)
    }

    // MARK: Scale (§9.2)

    /// Display 64–80 / Bold — the gauge score number, with tight tracking (≈ -0.04em) and tabular
    /// digits so a changing value never reflows.
    public static func display(_ size: CGFloat = 72) -> Font {
        systemFace(size, weight: .bold).monospacedDigit()
    }

    /// The tight tracking for big display numbers (≈ -0.04em). Apply alongside
    /// `display(_:)` at the use site, e.g. `.tracking(StrandFont.displayTracking(72))`.
    public static func displayTracking(_ size: CGFloat = 72) -> CGFloat {
        -size * 0.04
    }

    /// A numeric style at an arbitrary size/weight, bold by default. Tabular so live values align.
    /// (The name predates the move from SF Rounded to SF Pro; it is the same face as every other style.)
    public static func rounded(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        systemFace(size, weight: weight).monospacedDigit()
    }

    /// Title1 34 / Bold (Large Title). Screen titles. Scales with Dynamic Type.
    public static let title1 = Font.system(.largeTitle, weight: .bold)

    /// Title2 22 / Semibold. Section titles. Scales with Dynamic Type.
    public static let title2 = Font.system(.title2, weight: .semibold)

    /// Headline 17 / Semibold. Card and row titles, the same size as body so a title leads by weight.
    public static let headline = Font.system(.headline, weight: .semibold)

    /// Body 17 / Regular. Scales with Dynamic Type.
    public static let body = Font.system(.body, weight: .regular)

    /// Subhead 15. Scales with Dynamic Type.
    public static let subhead = Font.system(.subheadline, weight: .regular)

    /// Caption 12. Scales with Dynamic Type.
    public static let caption = Font.system(.caption, weight: .regular)

    /// Footnote 13. Scales with Dynamic Type.
    public static let footnote = Font.system(.footnote, weight: .regular)

    /// Overline 12 / Semibold, tracked (`strandOverline()` applies the tracking and capitals).
    /// Sparing ALL-CAPS labels. Scales with Dynamic Type.
    ///
    /// Also the face for compact status copy in constrained chrome (the Today header's sync capsule),
    /// used there WITHOUT the tracking — that is sentence case, not an overline, and the letter-spacing
    /// is what makes an overline read as one.
    public static let overline = Font.system(.caption, weight: .semibold)

    /// `overline` at a custom point size: the same face, weight and Dynamic-Type scaling (relative to
    /// `.caption`), just smaller. Lets a caller shrink an ALL-CAPS label to fit a small container
    /// without losing accessibility text-scaling.
    public static func overlineScaled(_ size: CGFloat) -> Font {
        #if canImport(UIKit)
        let base = UIFont.systemFont(ofSize: size, weight: .semibold)
        return Font(UIFontMetrics(forTextStyle: .caption1).scaledFont(for: base))
        #elseif canImport(AppKit)
        return Font(NSFont.systemFont(ofSize: size, weight: .semibold))
        #else
        return systemFace(size, weight: .semibold)
        #endif
    }

    /// Mono 13 (SF Mono) — raw / log views. Tabular by nature.
    public static let mono = Font.system(size: 13, weight: .regular, design: .monospaced)

    // MARK: Numeric variants (tabular digits)

    /// A numeric style at an arbitrary size/weight, for live values, with tabular digits. It renders
    /// at exactly the size asked for. This is the tile/value numeral.
    public static func number(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        systemFace(size, weight: weight).monospacedDigit()
    }

    /// Body number, for inline live values that should align. Scales with Dynamic
    /// Type alongside its sibling `body`/`caption` labels so a value and its label stay matched.
    public static let bodyNumber = Font.system(.body, weight: .medium).monospacedDigit()

    /// Caption number, for small live values (sparklines, chips). Scales with Dynamic Type.
    public static let captionNumber = Font.system(.caption, weight: .medium).monospacedDigit()

    /// Mono at an arbitrary size.
    public static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    public static let statValue = number(34)

    /// Tracking for compact uppercase labels, shared with Compose.
    public static let overlineTracking: CGFloat = 0.45
}

// MARK: - Text helpers

public extension Text {
    /// Style as an overline label: uppercase semibold with secondary ink.
    func strandOverline() -> some View {
        self.font(StrandFont.overline)
            .tracking(StrandFont.overlineTracking)
            .textCase(.uppercase)
            .foregroundStyle(StrandPalette.textSecondary)
    }
}

public extension View {
    /// Convenience: an overline-styled label string.
    static func strandOverline(_ string: String) -> some View {
        Text(string).strandOverline()
    }
}

#if DEBUG
#Preview("Typography") {
    ScrollView {
        VStack(alignment: .leading, spacing: 18) {
            Text("88").font(StrandFont.display(72)).tracking(StrandFont.displayTracking(72)).foregroundStyle(StrandPalette.textPrimary)
            Text("Title 1 / Bold 28").font(StrandFont.title1).foregroundStyle(StrandPalette.textPrimary)
            Text("Title 2 / Semibold 22").font(StrandFont.title2).foregroundStyle(StrandPalette.textPrimary)
            Text("Headline / Semibold 17").font(StrandFont.headline).foregroundStyle(StrandPalette.textPrimary)
            Text("Body / Regular 15 — the thread of you, read in full.")
                .font(StrandFont.body).foregroundStyle(StrandPalette.textPrimary)
            Text("Subhead 13").font(StrandFont.subhead).foregroundStyle(StrandPalette.textSecondary)
            Text("Caption 12").font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
            Text("Footnote 11").font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
            Text("Overline").strandOverline()
            Text("0xAA 41 00 1c crc32=f3a1  mono 13").font(StrandFont.mono).foregroundStyle(StrandPalette.textSecondary)
            HStack(spacing: 4) {
                Text("HRV").font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                Text("62").font(StrandFont.bodyNumber).foregroundStyle(StrandPalette.textPrimary)
                Text("ms").font(StrandFont.caption).foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .frame(width: 520, height: 620)
    .background(StrandPalette.surfaceBase)
    .preferredColorScheme(.dark)
}
#endif
