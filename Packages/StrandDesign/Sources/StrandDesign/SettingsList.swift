import SwiftUI

// MARK: - Settings hub list
//
// The Settings landing page is a set of grouped rounded cards. Each row is a filled colour tile with a
// white glyph, a headline title, an optional subhead description and a trailing chevron, and opens the
// page that holds the controls. The subpages reuse the same card, inset and divider, so a control row
// and a hub row read as one list. These are the shared pieces; the screen decides which rows exist and
// where each one goes. Mirrors the Android `SettingsHubGroup` / `SettingsHubRow` in SettingsComponents.kt.
//
// Group related actions inside one control surface with inset dividers.

public extension NoopMetrics {
    /// Side of the filled icon tile on a Settings hub row.
    static let settingsTileSize: CGFloat = 30
    /// Corner radius of that tile: a rounded square, not a circle.
    static let settingsTileRadius: CGFloat = 7
    /// Minimum row height, so a row with no description still reads as a full row.
    static let settingsRowMinHeight: CGFloat = rowMinHeight
    /// Inset of the hairline between rows, from each card edge.
    static let settingsDividerInset: CGFloat = space3
}

/// The filled rounded-square icon on a Settings hub row: a white SF Symbol on the tile colour, lit
/// slightly lighter at the top.
public struct SettingsTileIcon: View {
    let systemImage: String
    let tint: Color

    public init(systemImage: String, tint: Color) {
        self.systemImage = systemImage
        self.tint = tint
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: NoopMetrics.settingsTileRadius, style: .continuous)
            .fill(tint)
            .overlay(
                RoundedRectangle(cornerRadius: NoopMetrics.settingsTileRadius, style: .continuous)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0)],
                                         startPoint: .top, endPoint: .bottom))
            )
            .frame(width: NoopMetrics.settingsTileSize, height: NoopMetrics.settingsTileSize)
            .overlay {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.white)
            }
            .accessibilityHidden(true)
    }
}

/// One Settings hub row's label: tile, title, optional description, chevron. Wrap it in whatever opens
/// the destination (a `NavigationLink`, or a `Button` for a sheet).
public struct SettingsHubRowLabel: View {
    let systemImage: String
    let tint: Color
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey?

    public init(systemImage: String, tint: Color, title: LocalizedStringKey, subtitle: LocalizedStringKey? = nil) {
        self.systemImage = systemImage
        self.tint = tint
        self.title = title
        self.subtitle = subtitle
    }

    public var body: some View {
        HStack(spacing: NoopMetrics.gap) {
            SettingsTileIcon(systemImage: systemImage, tint: tint)
            VStack(alignment: .leading, spacing: NoopMetrics.labelGap) {
                Text(title)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                if let subtitle {
                    Text(subtitle)
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textSecondary)
                        .lineLimit(2)
                }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: NoopMetrics.space2)
            Image(systemName: "chevron.right")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(StrandPalette.textTertiary)
                .accessibilityHidden(true)
        }
        .noopRowInsets()
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// A grouped card of Settings hub rows. Put a `SettingsHubDivider` between rows.
public struct SettingsHubGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    public init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    public var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .noopControlSurface()
        .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
    }
}

/// The hairline between two hub rows. It spans the card, inset `settingsDividerInset` from both edges,
/// as on the reference card, rather than starting under the text.
public struct SettingsHubDivider: View {
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(StrandPalette.hairline)
            .frame(height: 0.5)
            .padding(.horizontal, NoopMetrics.settingsDividerInset)
            .accessibilityHidden(true)
    }
}
