import SwiftUI

// MARK: - Settings hub list
//
// The Settings landing page is a set of grouped rounded cards. Each row is a filled colour tile with a
// white glyph, a title, an optional one-line description and a trailing chevron, and opens the page
// that holds the controls. These are the shared pieces; the screen decides which rows exist and where
// each one goes. Mirrors the Android `SettingsHubGroup` / `SettingsHubRow` in SettingsComponents.kt.

public extension NoopMetrics {
    /// Side of the filled icon tile on a Settings hub row.
    static let settingsTileSize: CGFloat = 34
    /// Corner radius of that tile: a rounded square, not a circle.
    static let settingsTileRadius: CGFloat = 9
    /// Minimum row height, so a row with no description still reads as a full row.
    static let settingsRowMinHeight: CGFloat = 60
}

/// The filled rounded-square icon on a Settings hub row: a white SF Symbol on a solid tile colour.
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
            .frame(width: NoopMetrics.settingsTileSize, height: NoopMetrics.settingsTileSize)
            .overlay {
                Image(systemName: systemImage)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: 17, weight: .semibold))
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
        HStack(spacing: NoopMetrics.space4) {
            SettingsTileIcon(systemImage: systemImage, tint: tint)
            VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                Text(title)
                    .font(StrandFont.body.weight(.semibold))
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
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(StrandPalette.textTertiary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: NoopMetrics.settingsRowMinHeight)
        .padding(.horizontal, NoopMetrics.space4)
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
        .padding(.vertical, NoopMetrics.space1)
        .background(
            RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous)
                .fill(StrandPalette.surfaceRaised)
        )
        .clipShape(RoundedRectangle(cornerRadius: NoopMetrics.cardRadius, style: .continuous))
    }
}

/// The hairline between two hub rows. It starts after the icon tile, under the text, as in a grouped
/// system list.
public struct SettingsHubDivider: View {
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(StrandPalette.hairline)
            .frame(height: 0.5)
            .padding(.leading, NoopMetrics.space4 + NoopMetrics.settingsTileSize + NoopMetrics.space4)
            .padding(.trailing, NoopMetrics.space4)
            .accessibilityHidden(true)
    }
}
