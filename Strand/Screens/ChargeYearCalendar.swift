import SwiftUI
import StrandDesign
import WhoopStore
import Foundation

// MARK: - Charge calendar on the Charge detail page
//
// The whole-history recovery `YearHeatStrip` that used to close the Trends screen. Trends is gone, so it
// is a section of the Charge (recovery) metric detail page, under the chart and the averages, drawn like
// the page's other sections: a hairline, an overline, then the content, with no card of its own.
// Twin of the Android `ChargeCalendarSection`.

struct ChargeYearCalendarSection: View {
    /// Full daily history, oldest → newest.
    let days: [DailyMetric]
    /// True when the page's range control is on ALL: the strip then spans the whole history instead of
    /// the past year, as the Trends strip did under its own ALL range.
    let showsAllHistory: Bool

    // yyyy-MM-dd → Date (en_US_POSIX, UTC), the same keying every banked day uses.
    private static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        // Always at least a full year for context; all history on ALL.
        let stripDays = showsAllHistory ? max(days.count, 365) : 365
        let recoveryDays: [RecoveryDay] = days.suffix(stripDays).compactMap { d in
            guard let dt = Self.dayParser.date(from: d.day) else { return nil }
            return RecoveryDay(date: dt, score: d.recovery)
        }
        let title = (showsAllHistory && days.count > 365)
            ? String(localized: "Charge (all history)") : String(localized: "Charge (past year)")
        let scored = recoveryDays.filter { $0.score != nil }.count
        VStack(alignment: .leading, spacing: NoopMetrics.space6) {
            Rectangle().fill(StrandPalette.hairline).frame(height: 0.5)
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Calendar").strandOverline().accessibilityAddTraits(.isHeader)
                    Spacer(minLength: NoopMetrics.space2)
                    Text("\(scored) days")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                }
                Text(verbatim: title)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                ScrollView(.horizontal, showsIndicators: false) {
                    YearHeatStrip(days: recoveryDays).padding(.vertical, NoopMetrics.space1 / 2)
                }
                legend
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var legend: some View {
        HStack(spacing: NoopMetrics.space2) {
            Text("Depleted")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
                .fixedSize()
            LinearGradient(gradient: StrandPalette.recoveryGradient, startPoint: .leading, endPoint: .trailing)
                .frame(maxWidth: .infinity)
                .frame(height: NoopMetrics.indicatorTrackHeight)
                .clipShape(Capsule())
                .accessibilityHidden(true)
            Text("Peaked")
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
                .fixedSize()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Charge scale, depleted to peaked")
    }
}
