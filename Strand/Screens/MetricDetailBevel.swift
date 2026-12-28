import SwiftUI
import Charts
import StrandDesign

// The metric detail page's building blocks: the smoothed trend chart, the range stepper, and the
// "What is it?" / "How to improve" guide cards. `MetricDetailView` composes them; nothing here reads the
// repository, so every value on screen still comes from the one series that view loads.

// MARK: - Smoothing

/// The trailing calendar-window mean drawn as the chart's line. Twin of Kotlin `MetricDetailSmoothing`;
/// both are pinned to the same oracle output, so a reading smooths to the same number on either platform.
enum MetricDetailSmoothing {
    /// Calendar days in the window, including the day being smoothed.
    static let windowDays = 7

    /// For each reading, the mean of every reading dated within the `windowDays` calendar days ending on
    /// it. `days` are `yyyy-MM-dd`, ascending, one entry per value. A day that does not parse stands alone.
    static func trailingMean(days: [String], values: [Double]) -> [Double] {
        precondition(days.count == values.count)
        let epochs = days.map(epochDay)
        var out: [Double] = []
        out.reserveCapacity(values.count)
        for i in values.indices {
            guard let end = epochs[i] else { out.append(values[i]); continue }
            var sum = 0.0
            var n = 0
            var j = i
            while j >= 0 {
                guard let e = epochs[j] else { j -= 1; continue }
                if end - e >= windowDays { break }
                sum += values[j]
                n += 1
                j -= 1
            }
            out.append(sum / Double(n))
        }
        return out
    }

    /// Days since 1970-01-01 for a `yyyy-MM-dd` string, by the civil-calendar formula, so no time zone or
    /// formatter can move it. Nil when the string does not have that shape.
    static func epochDay(_ day: String) -> Int? {
        let parts = day.split(separator: "-")
        guard parts.count == 3, let y0 = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...31).contains(d) else { return nil }
        let y = m <= 2 ? y0 - 1 : y0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (m + 9) % 12
        let doy = (153 * mp + 2) / 5 + d - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }
}

// MARK: - Chart

/// One plotted day: the reading itself (drawn as a faint bar) and its smoothed value (the line).
struct MetricDetailPoint: Identifiable {
    let day: String
    let date: Date
    let value: Double
    let smoothed: Double
    /// Readings in different segments are never joined by the line (VO₂max splits on an estimator change).
    let segment: String
    var id: String { day }
}

/// The detail chart: faint bars for each day's reading, the smoothed line coloured by value with hollow
/// markers, the newest point lit, and a dotted reference line when the metric has one.
struct MetricDetailChart: View {
    let points: [MetricDetailPoint]
    let gradient: Gradient
    let accent: Color
    let valueRange: ClosedRange<Double>
    /// The reader's normal, or zero for a deviation; nil draws no reference line.
    let reference: Double?
    let valueFormat: (Double) -> String
    let accessibilitySummary: String

    /// Past this many points a marker per day turns the line into beads, so only the line is drawn.
    private static let markerLimit = 45

    var body: some View {
        let barFloor = reference ?? valueRange.lowerBound
        let showsMarkers = points.count <= Self.markerLimit
        let lastID = points.last?.id
        Chart {
            ForEach(points) { p in
                BarMark(
                    x: .value("Day", p.date, unit: .day),
                    yStart: .value("Floor", barFloor),
                    yEnd: .value("Reading", p.value),
                    width: .ratio(0.45)
                )
                .foregroundStyle(StrandPalette.textTertiary.opacity(0.22))
            }
            if let reference {
                RuleMark(y: .value("Reference", reference))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            ForEach(points) { p in
                LineMark(
                    x: .value("Day", p.date, unit: .day),
                    y: .value("Smoothed", p.smoothed),
                    series: .value("Segment", p.segment)
                )
                .interpolationMethod(.catmullRom)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .foregroundStyle(LinearGradient(gradient: gradient, startPoint: .bottom, endPoint: .top))
            }
            ForEach(points) { p in
                if p.id == lastID {
                    PointMark(x: .value("Day", p.date, unit: .day), y: .value("Smoothed", p.smoothed))
                        .symbol {
                            Circle()
                                .fill(accent)
                                .frame(width: 11, height: 11)
                                .overlay(Circle().stroke(StrandPalette.surfaceBase, lineWidth: 2))
                                .shadow(color: accent.opacity(0.8), radius: 6)
                        }
                } else if showsMarkers {
                    PointMark(x: .value("Day", p.date, unit: .day), y: .value("Smoothed", p.smoothed))
                        .symbol {
                            Circle()
                                .fill(StrandPalette.surfaceBase)
                                .frame(width: 7, height: 7)
                                .overlay(Circle().stroke(accent, lineWidth: 1.5))
                        }
                }
            }
        }
        .chartYScale(domain: valueRange)
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { v in
                AxisGridLine().foregroundStyle(StrandPalette.hairline)
                AxisValueLabel {
                    if let d = v.as(Double.self) {
                        Text(verbatim: valueFormat(d))
                            .font(StrandFont.caption)
                            .foregroundStyle(StrandPalette.textTertiary)
                    }
                }
            }
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: accessibilitySummary))
    }
}

/// The key under the chart: what the line and the bars each are.
struct MetricDetailChartLegend: View {
    let accent: Color

    var body: some View {
        HStack(spacing: NoopMetrics.space4) {
            HStack(spacing: NoopMetrics.space1) {
                ZStack {
                    Capsule().fill(accent).frame(width: 14, height: 2)
                    Circle().fill(StrandPalette.surfaceBase).frame(width: 6, height: 6)
                        .overlay(Circle().stroke(accent, lineWidth: 1.5))
                }
                Text("Smoothed average")
            }
            HStack(spacing: NoopMetrics.space1) {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(StrandPalette.textTertiary.opacity(0.6))
                Text("Actual data")
            }
        }
        .font(StrandFont.footnote)
        .foregroundStyle(StrandPalette.textTertiary)
        .accessibilityElement(children: .combine)
    }
}

/// The empty chart area: said plainly, at the chart's own height so the page does not jump when data lands.
struct MetricDetailChartEmpty: View {
    var body: some View {
        VStack(spacing: NoopMetrics.space2) {
            Text("No data available")
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.textSecondary)
            Text("We were unable to detect any data.")
                .font(StrandFont.subhead)
                .foregroundStyle(StrandPalette.textTertiary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Range stepper

/// `‹ 30D 3M 6M 1Y 📅 ›`: step the window back and forward, pick its length, and reach the rarer lengths
/// from the calendar menu. The lengths are the platform's own segmented control (DESIGN_RULES rule 13); a
/// length that has not unlocked yet is left out of it, the same rule Android's segmented row follows. When
/// the selection lives in the calendar menu (7D, All), no segment is shown selected.
struct MetricDetailRangeStepper: View {
    let selected: ExploreRange
    let isUnlocked: (ExploreRange) -> Bool
    let canGoBack: Bool
    let canGoForward: Bool
    let onSelect: (ExploreRange) -> Void
    let onBack: () -> Void
    let onForward: () -> Void

    static let pills: [ExploreRange] = [.month, .quarter, .half, .year]
    static let more: [ExploreRange] = [.week, .all]

    static func shortLabel(_ r: ExploreRange) -> String {
        switch r {
        case .week: return String(localized: "7D")
        case .month: return String(localized: "30D")
        case .all: return String(localized: "All")
        default: return r.label
        }
    }

    /// nil while the selection is a menu range, so the segmented control shows nothing selected.
    private var segmentSelection: Binding<ExploreRange?> {
        Binding(
            get: { Self.pills.contains(selected) ? selected : nil },
            set: { if let r = $0 { onSelect(r) } }
        )
    }

    var body: some View {
        HStack(spacing: NoopMetrics.space2) {
            roundButton("chevron.left", label: "Previous range", enabled: canGoBack, action: onBack)
            let segments = Self.pills.filter(isUnlocked)
            if segments.isEmpty {
                // Under a month of history: 7D and All in the calendar menu are the whole choice.
                Spacer(minLength: 0)
            } else {
                Picker("Range", selection: segmentSelection) {
                    ForEach(segments, id: \.self) { r in
                        Text(Self.shortLabel(r)).tag(Optional(r))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }
            Menu {
                ForEach(Self.more, id: \.self) { r in
                    Button { onSelect(r) } label: {
                        if r == selected {
                            Label(Self.shortLabel(r), systemImage: "checkmark")
                        } else {
                            Text(Self.shortLabel(r))
                        }
                    }
                    .disabled(!isUnlocked(r))
                }
            } label: {
                Image(systemName: "calendar")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Self.more.contains(selected) ? StrandPalette.textPrimary : StrandPalette.textSecondary)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Self.more.contains(selected)
                                              ? StrandPalette.surfaceOverlay : StrandPalette.surfaceInset))
            }
            .menuIndicator(.hidden)
            .accessibilityLabel(Text("More ranges"))
            roundButton("chevron.right", label: "Next range", enabled: canGoForward, action: onForward)
        }
    }

    private func roundButton(_ icon: String, label: LocalizedStringKey, enabled: Bool,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(StrandPalette.textPrimary)
                .frame(width: 34, height: 38)
                .contentShape(Rectangle())
        }
        .tapButtonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : StrandPalette.disabledOpacity)
        .accessibilityLabel(Text(label))
    }
}

// MARK: - Rolling averages

/// The 7-, 30- and 90-day means under the chart. Twin of Kotlin `MetricDetailAverages`, pinned to the same
/// oracle output by `MetricDetailSmoothingTest`.
enum MetricDetailAverages {
    static let spans = [7, 30, 90]

    /// Indices of the readings dated within `span` calendar days ending on the newest parseable day.
    static func indices(days: [String], span: Int) -> [Int] {
        let epochs = days.map(MetricDetailSmoothing.epochDay)
        guard let end = epochs.compactMap({ $0 }).max() else { return [] }
        return epochs.indices.filter { i in
            guard let e = epochs[i] else { return false }
            return end - e < span
        }
    }

    /// The mean of those readings, or nil when fewer than half the span's days have one, so a single
    /// reading never stands in for a month.
    static func mean(days: [String], values: [Double], span: Int) -> Double? {
        let idx = indices(days: days, span: span)
        guard !idx.isEmpty, idx.count * 2 >= span else { return nil }
        return idx.reduce(0.0) { $0 + values[$1] } / Double(idx.count)
    }
}

/// `7-day   62 ms   ⁓⁓` rows: the mean, or "Not enough data", and a small line of the readings behind it.
struct MetricDetailAveragesList: View {
    let days: [String]
    let values: [Double]
    let format: (Double) -> String
    let accent: Color

    var body: some View {
        VStack(spacing: 0) {
            ForEach(MetricDetailAverages.spans.indices, id: \.self) { i in
                let span = MetricDetailAverages.spans[i]
                let mean = MetricDetailAverages.mean(days: days, values: values, span: span)
                let spark = mean == nil ? [] : MetricDetailAverages.indices(days: days, span: span).map { values[$0] }
                if i > 0 { Rectangle().fill(StrandPalette.hairline).frame(height: 0.5) }
                HStack(spacing: NoopMetrics.space3) {
                    Text(Self.label(span))
                        .font(StrandFont.body)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .frame(width: 80, alignment: .leading)
                    Text(verbatim: mean.map(format) ?? String(localized: "Not enough data"))
                        .font(mean == nil ? StrandFont.body : StrandFont.body.weight(.semibold))
                        .foregroundStyle(mean == nil ? StrandPalette.textSecondary : StrandPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Spacer(minLength: NoopMetrics.space2)
                    MetricDetailSparkline(values: spark, color: accent)
                        .frame(width: 100, height: 24)
                        .accessibilityHidden(true)
                }
                .padding(.vertical, NoopMetrics.space4)
                .accessibilityElement(children: .combine)
            }
        }
    }

    static func label(_ span: Int) -> LocalizedStringKey {
        switch span {
        case 7: return "7-day"
        case 30: return "30-day"
        default: return "90-day"
        }
    }
}

/// A plain polyline scaled to its own range; a flat hairline when there is nothing to draw.
struct MetricDetailSparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            if values.count < 2 {
                Path { p in
                    p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
                .stroke(StrandPalette.hairline, lineWidth: 1)
            } else {
                let lo = values.min() ?? 0, hi = values.max() ?? 1
                let span = hi - lo == 0 ? 1 : hi - lo
                Path { p in
                    for (i, v) in values.enumerated() {
                        let pt = CGPoint(x: geo.size.width * CGFloat(i) / CGFloat(values.count - 1),
                                         y: geo.size.height * (1 - CGFloat((v - lo) / span)))
                        if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

// MARK: - Guide

/// What a metric is and a few everyday ways to improve it. Only the headline metrics carry one; every other
/// detail page simply ends after its chart. Twin of Kotlin `MetricGuide`.
struct MetricGuide {
    struct Tip {
        let icon: String
        let title: String
        let body: String
    }
    /// How quickly the metric moves with habits: a short label and a point on a Days–Weeks–Months track.
    struct Pace {
        let label: String
        let position: Double
    }
    let whatIs: String
    let tips: [Tip]
    let pace: Pace

    static func forKey(_ key: String) -> MetricGuide? {
        switch key {
        case "recovery":
            return MetricGuide(
                whatIs: String(localized: "Charge is NOOP's daily read of how recovered you are. It weighs last night's HRV against your own baseline, plus resting heart rate, sleep, breathing rate and skin temperature."),
                tips: [
                    Tip(icon: "bed.double.fill", title: String(localized: "Protect your sleep"),
                        body: String(localized: "A regular bedtime and enough hours give your body time to recover.")),
                    Tip(icon: "wineglass.fill", title: String(localized: "Go easy on late alcohol"),
                        body: String(localized: "Alcohol close to bedtime tends to lower HRV and raise resting heart rate overnight.")),
                    Tip(icon: "figure.walk", title: String(localized: "Balance hard and easy days"),
                        body: String(localized: "Follow a big effort with a lighter day so your body can catch up.")),
                ],
                pace: Pace(label: String(localized: "Day to day"), position: 0.08))
        case "strain":
            return MetricGuide(
                whatIs: String(localized: "Effort measures how hard your heart worked today. Time in higher heart rate zones counts more, so easy days sit low and an all-out day nears the top of the scale."),
                tips: [
                    Tip(icon: "bolt.heart.fill", title: String(localized: "Match effort to your Charge"),
                        body: String(localized: "Push harder on high Charge days and keep it lighter when Charge is low.")),
                    Tip(icon: "chart.line.uptrend.xyaxis", title: String(localized: "Build up gradually"),
                        body: String(localized: "Raise your weekly effort a little at a time rather than in big jumps.")),
                    Tip(icon: "figure.walk", title: String(localized: "Count easy movement too"),
                        body: String(localized: "Walking and light activity add up across the day.")),
                ],
                pace: Pace(label: String(localized: "Day to day"), position: 0.08))
        case "sleep_performance":
            return MetricGuide(
                whatIs: String(localized: "Rest scores last night's sleep against what your body needed, taking in how long you slept, how well you slept and how steady your timing has been."),
                tips: [
                    Tip(icon: "clock.fill", title: String(localized: "Keep a steady schedule"),
                        body: String(localized: "Going to bed and waking at similar times helps your body settle into sleep.")),
                    Tip(icon: "moon.fill", title: String(localized: "Wind down before bed"),
                        body: String(localized: "Dim the lights and put screens away for a while before you sleep.")),
                    Tip(icon: "thermometer.snowflake", title: String(localized: "Keep your room cool and dark"),
                        body: String(localized: "A cool, dark and quiet room makes deeper sleep easier.")),
                ],
                pace: Pace(label: String(localized: "Day to day"), position: 0.08))
        case "hrv":
            return MetricGuide(
                whatIs: String(localized: "Heart rate variability is the small change in time between heartbeats. NOOP reads it while you sleep. A number above your own normal usually means your body is well recovered."),
                tips: [
                    Tip(icon: "bed.double.fill", title: String(localized: "Sleep well and consistently"),
                        body: String(localized: "Regular, sufficient sleep is one of the strongest supports for HRV.")),
                    Tip(icon: "wineglass.fill", title: String(localized: "Limit late alcohol and big meals"),
                        body: String(localized: "Both can lower HRV during the night that follows.")),
                    Tip(icon: "wind", title: String(localized: "Manage stress"),
                        body: String(localized: "Slow breathing, time outdoors and rest days can help your HRV recover.")),
                ],
                pace: Pace(label: String(localized: "4–8 weeks"), position: 0.75))
        case "rhr":
            return MetricGuide(
                whatIs: String(localized: "Resting heart rate is how many times your heart beats per minute at rest. NOOP measures it while you sleep. A number below your own normal often goes with good recovery."),
                tips: [
                    Tip(icon: "figure.run", title: String(localized: "Stay active"),
                        body: String(localized: "Regular aerobic exercise tends to lower resting heart rate over time.")),
                    Tip(icon: "drop.fill", title: String(localized: "Drink enough water"),
                        body: String(localized: "Dehydration can push your heart rate up overnight.")),
                    Tip(icon: "cross.case.fill", title: String(localized: "Watch for illness and stress"),
                        body: String(localized: "A rise above your normal can be an early sign your body is under strain.")),
                ],
                pace: Pace(label: String(localized: "2–6 weeks"), position: 0.6))
        case "resp_rate":
            return MetricGuide(
                whatIs: String(localized: "Respiratory rate is how many breaths you take per minute while you sleep. It tends to stay steady from night to night, so a change from your own normal is worth noticing."),
                tips: [
                    Tip(icon: "waveform.path", title: String(localized: "Notice sudden changes"),
                        body: String(localized: "A jump above your normal can come with illness, alcohol or a hard day.")),
                    Tip(icon: "nose.fill", title: String(localized: "Keep your airways clear"),
                        body: String(localized: "Allergies, congestion and sleeping position can all affect your breathing.")),
                    Tip(icon: "bed.double.fill", title: String(localized: "Rest when you're run down"),
                        body: String(localized: "Giving your body time to recover helps your breathing settle again.")),
                ],
                pace: Pace(label: String(localized: "Months"), position: 0.95))
        case "skin_temp":
            return MetricGuide(
                whatIs: String(localized: "Skin temperature is measured at your wrist while you sleep. NOOP compares it with your own baseline, because the change from your normal says more than the number itself."),
                tips: [
                    Tip(icon: "thermometer.medium", title: String(localized: "Keep your bedroom comfortable"),
                        body: String(localized: "A cool, steady room temperature makes nightly readings easier to compare.")),
                    Tip(icon: "applewatch", title: String(localized: "Wear your strap the same way"),
                        body: String(localized: "A consistent fit gives more reliable readings from night to night.")),
                    Tip(icon: "calendar", title: String(localized: "Look for a pattern"),
                        body: String(localized: "A rise over several nights can come with illness, alcohol or your cycle.")),
                ],
                pace: Pace(label: String(localized: "Night to night"), position: 0.08))
        case "spo2":
            return MetricGuide(
                whatIs: String(localized: "Blood oxygen is the share of your red blood cells carrying oxygen. NOOP estimates it while you sleep. For most people it stays between about 95% and 100%."),
                tips: [
                    Tip(icon: "applewatch", title: String(localized: "Check your strap fit"),
                        body: String(localized: "A snug strap just above the wrist bone gives steadier readings.")),
                    Tip(icon: "mountain.2.fill", title: String(localized: "Allow for altitude"),
                        body: String(localized: "Readings usually dip at high altitude and recover as you adjust.")),
                    Tip(icon: "lungs.fill", title: String(localized: "Breathe freely"),
                        body: String(localized: "Congestion or illness can lower overnight readings for a while.")),
                ],
                pace: Pace(label: String(localized: "Months"), position: 0.95))
        default:
            return nil
        }
    }
}

/// The guide under the chart: how to improve, how fast it changes, and what the metric is.
struct MetricGuideSections: View {
    let title: String
    let guide: MetricGuide
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: NoopMetrics.sectionGap) {
            hairline
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                Text("How to improve").strandOverline().accessibilityAddTraits(.isHeader)
                ForEach(guide.tips.indices, id: \.self) { i in
                    let tip = guide.tips[i]
                    HStack(alignment: .top, spacing: NoopMetrics.space4) {
                        Image(systemName: tip.icon)
                            .font(.system(size: 20, weight: .regular))
                            .foregroundStyle(accent)
                            .frame(width: 30)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: NoopMetrics.labelGap) {
                            Text(verbatim: tip.title)
                                .font(StrandFont.headline)
                                .foregroundStyle(StrandPalette.textPrimary)
                            Text(verbatim: tip.body)
                                .font(StrandFont.subhead)
                                .foregroundStyle(StrandPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            hairline
            VStack(alignment: .leading, spacing: NoopMetrics.space4) {
                Text("How fast it changes").strandOverline().accessibilityAddTraits(.isHeader)
                HStack(alignment: .center, spacing: NoopMetrics.space5) {
                    Text(verbatim: guide.pace.label)
                        .font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .fixedSize()
                    MetricDetailPaceTrack(position: guide.pace.position, accent: accent)
                }
                .accessibilityElement(children: .combine)
            }
            hairline
            VStack(alignment: .leading, spacing: NoopMetrics.space3) {
                Text("About \(title)").strandOverline().accessibilityAddTraits(.isHeader)
                Text(verbatim: guide.whatIs)
                    .font(StrandFont.body)
                    .foregroundStyle(StrandPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("NOOP is not a medical device. Always talk to your healthcare provider about your results and any health concerns.")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, NoopMetrics.space2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hairline: some View {
        Rectangle().fill(StrandPalette.hairline).frame(height: 0.5)
    }
}

/// A track from Days to Months with a dot where the metric sits.
struct MetricDetailPaceTrack: View {
    let position: Double
    let accent: Color

    var body: some View {
        VStack(spacing: NoopMetrics.space2) {
            GeometryReader { geo in
                let x = geo.size.width * CGFloat(min(max(position, 0), 1))
                ZStack(alignment: .leading) {
                    Capsule().fill(StrandPalette.surfaceInset).frame(height: 4)
                    Capsule().fill(accent).frame(width: x, height: 4)
                    Circle().fill(accent).frame(width: 14, height: 14).offset(x: x - 7)
                }
                .frame(maxHeight: .infinity)
            }
            .frame(height: 14)
            HStack {
                Text("Days")
                Spacer()
                Text("Weeks")
                Spacer()
                Text("Months")
            }
            .font(StrandFont.subhead)
            .foregroundStyle(StrandPalette.textSecondary)
        }
    }
}
