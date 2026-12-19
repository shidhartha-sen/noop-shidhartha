import SwiftUI
import StrandDesign
import StrandAnalytics
import WhoopStore
import Foundation

// MARK: - Week in review on Today
//
// The week-in-review digest (#208) with prev/next week browsing (#710) and the share-recap PNG export.
// It used to sit at the top of the Trends screen; Trends is gone, so it lives at the foot of Today
// (both the liquid and the classic Today, on iPhone and Mac). Twin of the Android `WeekInReviewCard`.
//
// The header card carries the title, the share button and the week stepper. The digest itself draws its
// own flat cards (`WeeklyDigestContent`), so it sits under the header card rather than inside it: a card
// inside a card is not a card (DESIGN_RULES rule 12).

struct WeekInReviewCard: View {
    @EnvironmentObject var repo: Repository
    /// Current appearance, passed into the off-screen recap render so the shared PNG matches the app.
    @Environment(\.colorScheme) private var colorScheme

    /// 0 = the week containing today; each step back is one Mon–Sun week earlier. Clamped so it never
    /// runs past the earliest day we hold (see `minWeekOffset` / `stepWeek`).
    @State private var weekOffset = 0

    var body: some View {
        // Hidden only when the WHOLE history is empty. An empty PAST week still shows the header and the
        // chevrons so the wearer can step to a week that does hold data.
        if !repo.days.isEmpty {
            let digest = WeeklyDigestSource.digest(from: repo.days, anchorDay: weekAnchorDay)
            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                NoopCard {
                    VStack(alignment: .leading, spacing: NoopMetrics.cardInnerSpacing) {
                        header(digest: digest)
                        weekNavBar(digest: digest)
                    }
                }
                if digest.isEmpty {
                    // This particular week had no readings. The chevrons above move on.
                    DataPendingNote(
                        title: "No readings this week",
                        message: "Step to another week with the arrows above to see its review.")
                } else {
                    WeeklyDigestContent(digest: digest, compact: true, showsHeader: false)
                }
            }
        }
    }

    // MARK: Header

    /// Title on the left, the share button on the right. Share is only offered when the selected week
    /// holds data, since there is nothing to export otherwise.
    private func header(digest: WeeklyDigest) -> some View {
        HStack(alignment: .center, spacing: NoopMetrics.space2) {
            Text("Week in review")
                .strandOverline()
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: NoopMetrics.space2)
            if !digest.isEmpty {
                Button { shareRecap(digest: digest) } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.accent)
                        .frame(width: NoopMetrics.compactControlSize, height: NoopMetrics.compactControlSize)
                        .contentShape(Rectangle())
                }
                .tapButtonStyle(.plain)
                .accessibilityLabel("Share recap")
            }
        }
    }

    /// Renders the selected week's digest (with its own header) to a PNG off-screen and hands it to the
    /// share sheet / Save panel, reusing TrendsReport's ImageRenderer path.
    private func shareRecap(digest: WeeklyDigest) {
        let page = WeeklyDigestContent(digest: digest, compact: true, showsHeader: true)
            .frame(width: 380)
            .padding(24)
            .background(StrandPalette.surfaceBase)
            .environment(\.colorScheme, colorScheme)
        TrendsReportRenderer.exportPNG(page: page, suggestedName: "noop-recap-\(weekAnchorDay).png")
    }

    // MARK: Week stepping

    /// The most negative `weekOffset` allowed: the number of whole weeks between the earliest day's week
    /// and this week. Beyond that there's no data to digest, so the back chevron disables. 0 when history
    /// is empty or unparseable (so we stay on this week).
    private var minWeekOffset: Int {
        guard
            let earliest = repo.days.first?.day,
            let earliestMon = WeeklyDigestEngine.mondayOfWeek(containing: earliest),
            let thisMon = WeeklyDigestEngine.mondayOfWeek(containing: Repository.localDayKey(Date()))
        else { return 0 }
        // Walk weeks back from this Monday until we pass the earliest week. Bounded by history length.
        var off = 0
        var mon = thisMon
        while mon > earliestMon && off > -520 {           // hard cap ~10 years so a bad date can't spin
            mon = WeeklyDigestEngine.addDays(mon, -7)
            off -= 1
        }
        return off
    }

    /// The anchor day (any day in the target week) for the current `weekOffset`: today shifted back by
    /// `weekOffset` whole weeks. The engine snaps it to that week's Monday.
    private var weekAnchorDay: String {
        WeeklyDigestEngine.addDays(Repository.localDayKey(Date()), weekOffset * 7)
    }

    /// Move the digest one week earlier (-1) or later (+1), clamped to [minWeekOffset, 0]: never into a
    /// future week, never past the earliest week we hold.
    private func stepWeek(_ delta: Int) {
        let next = weekOffset + delta
        weekOffset = max(minWeekOffset, min(0, next))
    }

    /// Prev/next week stepper. Back is clamped at the earliest week we hold; forward is clamped at this
    /// week (no future weeks). Flat accent chevrons, like the FullDayChartView day stepper (#597).
    private func weekNavBar(digest: WeeklyDigest) -> some View {
        let atOldest = weekOffset <= minWeekOffset
        let atNewest = weekOffset >= 0
        let daysSummary = String(localized: "\(digest.daysWithData)/7 days")
        let daysAccessibility = String(localized: "\(digest.daysWithData) of 7 days had data")
        return HStack(spacing: NoopMetrics.cardInnerSpacing) {
            Button { stepWeek(-1) } label: {
                Image(systemName: "chevron.left").font(StrandFont.headline.weight(.semibold))
            }
            .tapButtonStyle(.plain)
            .foregroundStyle(atOldest ? StrandPalette.textTertiary : StrandPalette.accent)
            .disabled(atOldest)
            .accessibilityLabel("Previous week")

            Spacer()
            VStack(spacing: NoopMetrics.spaceHalf) {
                Text(weekOffset == 0 ? String(localized: "This week") : weekOffsetLabel)
                    .font(StrandFont.headline)
                    .foregroundStyle(StrandPalette.textPrimary)
                Text("\(weeklyDigestRangeLabel(digest)) · \(daysSummary)")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .accessibilityLabel("\(weeklyDigestRangeLabel(digest)), \(daysAccessibility)")
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            Spacer()

            Button { stepWeek(1) } label: {
                Image(systemName: "chevron.right").font(StrandFont.headline.weight(.semibold))
            }
            .tapButtonStyle(.plain)
            .foregroundStyle(atNewest ? StrandPalette.textTertiary : StrandPalette.accent)
            .disabled(atNewest)
            .accessibilityLabel("Next week")
        }
        .accessibilityElement(children: .contain)
    }

    /// "Last week" for -1, else the count of weeks back ("3 weeks ago") for the stepper's centre label.
    private var weekOffsetLabel: String {
        let n = -weekOffset
        if n == 1 { return String(localized: "Last week") }
        return String(localized: "\(n) weeks ago")
    }
}
