import SwiftUI

/// Where a reading sits against a range the caller already holds. The pill never decides this itself.
public enum RangeStatus: Sendable {
    case within, elevated, low

    /// Icon tint: green check inside the range, amber warning outside it.
    public var iconTint: Color { self == .within ? StrandPalette.statusPositive : StrandPalette.statusWarning }

    var symbol: String { self == .within ? "checkmark" : "exclamationmark.triangle.fill" }
}

/// The reference metric card's status pill (2026-11-28 UI refresh): a capsule on the inset surface with
/// a leading check / warning symbol and the caller's range text ("within 66 – 71", "elevated > 51").
/// Twin of Android `RangeStatusPill`.
public struct RangeStatusPill: View {
    let text: String
    let status: RangeStatus

    public init(text: String, status: RangeStatus) {
        self.text = text
        self.status = status
    }

    public var body: some View {
        HStack(spacing: 5) {
            Image(systemName: status.symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(status.iconTint)
            Text(text)
                .font(StrandFont.caption)
                .foregroundStyle(StrandPalette.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule(style: .continuous).fill(StrandPalette.surfaceInset))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }
}
