import SwiftUI
import StrandAnalytics
import StrandDesign
import WhoopStore

// MARK: - Night detail (#today-hosted-cards)
//
// The Sleep tab's "Night detail" metric grid, extracted into a standalone view so it can ALSO be hosted
// in the Today tab. Both the Sleep tab and the Today host render THIS view from the SAME `SleepModel`, so
// the per-metric latest value / sparkline / typical caption can never diverge between the two surfaces
// (the parity contract). The card body + its `pctValue` / `rrValue` / `vsTypical` / `debtCaption` /
// `debtColor` / `spark` helpers are a verbatim lift of the former `SleepView.metricGrid` (and the helpers
// only it used); the seven series are computed once in `SleepModel.build` and read here.

/// The "Night detail" card. A grid of UNIFORM fixed-height StatTiles (Rest, Efficiency, Consistency,
/// Hours vs Needed, Restorative, Respiratory, Sleep Debt), each with its sparkline + typical caption,
/// rendered from the shared [SleepModel].
struct NightDetailCard: View {
    /// How the card lays out. `.grid` is the compact dashboard grid Today hosts; `.summary` is the Sleep
    /// screen's opening block: a contributors list attached under the score hero, then "Last night's sleep"
    /// as one full-width card per metric (Hours of sleep leading). Both read the SAME model values and the
    /// same formatting helpers, so the two can never disagree.
    enum Layout { case grid, summary }

    let model: SleepModel
    var layout: Layout = .grid

    private let tileColumns = [GridItem(.adaptive(minimum: 168), spacing: NoopMetrics.gap)]

    var body: some View {
        switch layout {
        case .grid: gridBody
        case .summary: summaryBody
        }
    }

    // MARK: - Summary layout (Sleep screen opening block)

    private var summaryBody: some View {
        let eff   = model.efficiency
        let cons  = model.consistency
        let need  = model.hoursVsNeeded
        let rest  = model.restorative
        let resp  = model.respiratory
        let debt  = model.sleepDebt
        let asleep = model.night.stages.asleep

        return VStack(alignment: .leading, spacing: NoopMetrics.sectionSpacing) {
            // Contributors: the inputs behind the score above, as one list card whose pointer ties it to
            // the hero gauge.
            VStack(spacing: 0) {
                ContributorPointer()
                    .fill(StrandPalette.surfaceRaised)
                    .frame(width: 22, height: 10)
                NoopCard(padding: 0) {
                    VStack(spacing: 0) {
                        contributorRow(icon: "hourglass", label: "Hours vs Needed", value: pctValue(need.latest))
                        Divider().overlay(StrandPalette.hairline).padding(.horizontal, NoopMetrics.cardPadding)
                        contributorRow(icon: "calendar", label: "Consistency", value: pctValue(cons.latest))
                        Divider().overlay(StrandPalette.hairline).padding(.horizontal, NoopMetrics.cardPadding)
                        contributorRow(icon: "bed.double", label: "Efficiency", value: pctValue(eff.latest))
                        Divider().overlay(StrandPalette.hairline).padding(.horizontal, NoopMetrics.cardPadding)
                        contributorRow(icon: "sparkles", label: "Restorative", value: pctValue(rest.latest))
                    }
                }
            }

            VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last night's sleep")
                        .font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text("Compared with your typical night")
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textSecondary)
                }

                NoopCard(padding: 0) {
                    VStack(spacing: 0) {
                        metricRow("Hours of sleep",
                                  value: asleep > 0 ? durationText(asleep) : "—",
                                  caption: model.typicalTotalMin.map { String(localized: "Typical \(durationText($0))") },
                                  accent: StrandPalette.restColor,
                                  spark: model.trendPoints.map(\.value))
                        rowDivider
                        metricRow("Hours vs Needed",
                                  value: pctValue(need.latest),
                                  caption: tileCaption(latestDay: need.latestDay, latest: need.latest,
                                                       typical: need.typical, suffix: "%"),
                                  accent: need.latest.map { StrandPalette.recoveryColor(min(100, $0)) } ?? StrandPalette.textPrimary,
                                  spark: need.series)
                        rowDivider
                        metricRow("Consistency",
                                  value: pctValue(cons.latest),
                                  caption: tileCaption(latestDay: cons.latestDay, latest: cons.latest,
                                                       typical: cons.typical, suffix: "%"),
                                  accent: cons.latest.map { StrandPalette.recoveryColor($0) } ?? StrandPalette.textPrimary,
                                  spark: cons.series)
                        rowDivider
                        metricRow("Efficiency",
                                  value: pctValue(eff.latest),
                                  caption: tileCaption(latestDay: eff.latestDay, latest: eff.latest,
                                                       typical: eff.typical, suffix: "%"),
                                  accent: StrandPalette.statusPositive,
                                  spark: eff.series)
                        rowDivider
                        metricRow("Restorative",
                                  value: pctValue(rest.latest),
                                  caption: tileCaption(latestDay: rest.latestDay, latest: rest.latest,
                                                       typical: rest.typical, suffix: "%"),
                                  accent: StrandPalette.sleepREM,
                                  spark: rest.series)
                        rowDivider
                        metricRow("Respiratory",
                                  value: rrValue(resp.latest),
                                  caption: tileCaption(latestDay: resp.latestDay, latest: resp.latest,
                                                       typical: resp.typical, suffix: " rpm", decimals: 1),
                                  accent: StrandPalette.metricPurple,
                                  spark: resp.series)
                        rowDivider
                        metricRow("Sleep Debt",
                                  value: debt.latest.map { durationText($0) } ?? "—",
                                  caption: nightDetailDebtCaption(debt.latest),
                                  accent: nightDetailDebtColor(debt.latest),
                                  spark: debt.series)
                    }
                }
            }
        }
    }

    private var rowDivider: some View {
        Divider().overlay(StrandPalette.hairline).padding(.horizontal, NoopMetrics.cardPadding)
    }

    /// One compact metric line: label with its comparison underneath, then a small trend line and the
    /// value on the right. Same values and captions as the grid tiles, in a fraction of the height.
    private func metricRow(_ label: LocalizedStringKey, value: String, caption: String?,
                           accent: Color, spark series: [Double]) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label).strandOverline()
                if let caption {
                    Text(caption)
                        .font(StrandFont.footnote)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 8)
            #if !os(watchOS)
            if let values = spark(series) {
                Sparkline(values: values, gradient: Gradient(colors: [accent, accent]),
                          lineWidth: 1.5, showsArea: false, showsHead: true, showsHover: false)
                    .frame(width: 64, height: 22)
                    .accessibilityHidden(true)
            }
            #endif
            Text(value)
                .font(StrandFont.number(20))
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minWidth: 64, alignment: .trailing)
        }
        .padding(.horizontal, NoopMetrics.cardPadding)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    /// One contributor line: icon, uppercase label, value on the right.
    private func contributorRow(icon: String, label: LocalizedStringKey, value: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(StrandPalette.textSecondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            Text(label).strandOverline()
            Spacer(minLength: 8)
            Text(value)
                .font(StrandFont.number(17))
                .foregroundStyle(StrandPalette.textPrimary)
        }
        .padding(.horizontal, NoopMetrics.cardPadding)
        .padding(.vertical, 16)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Grid layout (Today host)

    private var gridBody: some View {
        // Per-tile latest value + history series (for the sparkline) + typical mean.
        // All seven series are computed ONCE in the model build (each is a full pass over
        // repo.days/repo.sleeps) — here we only read the memoized results.
        let perf  = model.performance
        let eff   = model.efficiency
        let cons  = model.consistency
        let need  = model.hoursVsNeeded
        let rest  = model.restorative
        let resp  = model.respiratory
        let debt  = model.sleepDebt

        return VStack(alignment: .leading, spacing: NoopMetrics.gap) {
            SectionHeader("Night detail", overline: "Metrics")

            #if os(iOS)
            // On iOS, Sleep Debt is the actionable summary for the section, so it leads at the
            // full two-column width. The remaining six peer metrics keep the established 2 × 3 grid.
            StatTile(
                label: "Sleep Debt",
                value: debt.latest.map { durationText($0) } ?? "—",
                caption: nightDetailDebtCaption(debt.latest),
                accent: nightDetailDebtColor(debt.latest),
                sparkline: spark(debt.series),
                sparkColor: StrandPalette.metricRose)
                .frame(maxWidth: .infinity)
            #endif

            LazyVGrid(columns: tileColumns, alignment: .leading, spacing: NoopMetrics.gap) {

                StatTile(
                    label: "Rest",
                    value: pctValue(perf.latest),
                    caption: tileCaption(latestDay: perf.latestDay, latest: perf.latest,
                                         typical: perf.typical, suffix: "%"),
                    accent: perf.latest.map { StrandPalette.recoveryColor($0) } ?? StrandPalette.textPrimary,
                    sparkline: spark(perf.series),
                    sparkColor: StrandPalette.restColor)

                StatTile(
                    label: "Efficiency",
                    value: pctValue(eff.latest),
                    caption: tileCaption(latestDay: eff.latestDay, latest: eff.latest,
                                         typical: eff.typical, suffix: "%"),
                    accent: StrandPalette.statusPositive,
                    sparkline: spark(eff.series),
                    sparkColor: StrandPalette.statusPositive)

                StatTile(
                    label: "Consistency",
                    value: pctValue(cons.latest),
                    caption: tileCaption(latestDay: cons.latestDay, latest: cons.latest,
                                         typical: cons.typical, suffix: "%"),
                    accent: cons.latest.map { StrandPalette.recoveryColor($0) } ?? StrandPalette.textPrimary,
                    sparkline: spark(cons.series),
                    sparkColor: StrandPalette.metricCyan)

                StatTile(
                    label: "Hours vs Needed",
                    value: pctValue(need.latest),
                    caption: tileCaption(latestDay: need.latestDay, latest: need.latest,
                                         typical: need.typical, suffix: "%"),
                    accent: need.latest.map { StrandPalette.recoveryColor(min(100, $0)) } ?? StrandPalette.textPrimary,
                    sparkline: spark(need.series),
                    sparkColor: StrandPalette.restColor)

                StatTile(
                    label: "Restorative",
                    value: pctValue(rest.latest),
                    caption: tileCaption(latestDay: rest.latestDay, latest: rest.latest,
                                         typical: rest.typical, suffix: "%"),
                    accent: StrandPalette.sleepREM,
                    sparkline: spark(rest.series),
                    sparkColor: StrandPalette.sleepREM)

                StatTile(
                    label: "Respiratory",
                    value: rrValue(resp.latest),
                    caption: tileCaption(latestDay: resp.latestDay, latest: resp.latest,
                                         typical: resp.typical, suffix: " rpm", decimals: 1),
                    accent: StrandPalette.metricPurple,
                    sparkline: spark(resp.series),
                    sparkColor: StrandPalette.metricPurple)

                #if !os(iOS)
                // macOS keeps the original adaptive dashboard instead of stretching one
                // phone-width summary tile across an unbounded desktop detail pane.
                StatTile(
                    label: "Sleep Debt",
                    value: debt.latest.map { durationText($0) } ?? "—",
                    caption: nightDetailDebtCaption(debt.latest),
                    accent: nightDetailDebtColor(debt.latest),
                    sparkline: spark(debt.series),
                    sparkColor: StrandPalette.metricRose)
                #endif
            }
        }
    }

    // MARK: - Tile formatting (verbatim lift of the metricGrid-only SleepView helpers)

    private func pctValue(_ v: Double?) -> String {
        v.map { "\(Int($0.rounded()))%" } ?? "—"
    }

    private func rrValue(_ v: Double?) -> String {
        v.map { String(format: "%.1f", $0) } ?? "—"
    }

    /// #1946: a carried prior-day value is stamped "Carried · <date>" instead of "vs typical", so it
    /// is never passed off as tonight's read. Falls through to `vsTypical` when the value is today's
    /// own (or there is no value).
    private func tileCaption(latestDay: String?, latest: Double?, typical: Double?,
                             suffix: String, decimals: Int = 0) -> String {
        if let carried = SleepModel.carriedMetricCaption(latestDay: latestDay, latest: latest) {
            return carried
        }
        return vsTypical(latest, typical, suffix: suffix, decimals: decimals)
    }

    /// "+12% vs typical" / "−0.4 rpm vs typical" — the latest-vs-mean caption every tile carries.
    private func vsTypical(_ latest: Double?, _ typical: Double?, suffix: String, decimals: Int = 0) -> String {
        guard let latest, let typical, typical != 0 else { return String(localized: "vs typical - ") }
        let diff = latest - typical
        let sign = diff >= 0 ? "+" : "−"
        let mag = abs(diff)
        let num = decimals == 0 ? "\(Int(mag.rounded()))" : String(format: "%.\(decimals)f", mag)
        return String(localized: "\(sign)\(num)\(suffix) vs typical")
    }

    /// A sparkline needs at least two points; otherwise return nil so the tile stays clean.
    private func spark(_ series: [Double]) -> [Double]? {
        let tail = Array(series.suffix(30))
        return tail.count > 1 ? tail : nil
    }

    /// Minutes → "Xm" / "Yh Zm" (verbatim of `SleepView.durationText`). Kept local to the card so it
    /// renders identically whether hosted in Today or shown in the Sleep tab.
    private func durationText(_ minutes: Double) -> String {
        let m = Swift.max(0, Int(minutes.rounded()))
        if m < 60 { return String(localized: "\(m)m") }
        return String(localized: "\(m / 60)h \(m % 60)m")
    }
}

/// The small upward pointer that ties the contributors card to the score gauge above it.
private struct ContributorPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

func nightDetailDebtCaption(_ debt: Double?) -> String {
    guard let debt else { return String(localized: "vs need") }
    return debt < SleepDebt.onTargetBandMin ? String(localized: "On target") : String(localized: "Below need")
}

func nightDetailDebtColor(_ debt: Double?) -> Color {
    guard let debt else { return StrandPalette.textPrimary }
    switch debt {
    case ..<SleepDebt.onTargetBandMin: return StrandPalette.statusPositive
    case ..<60: return StrandPalette.statusWarning
    default: return StrandPalette.statusCritical
    }
}
