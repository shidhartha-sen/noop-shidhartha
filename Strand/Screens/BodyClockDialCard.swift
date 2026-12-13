import SwiftUI
import StrandAnalytics
import StrandDesign

/// A 24 h dial comparing the night actually slept against the chronotype-ideal window (#1680).
///
/// Layout, top to bottom: the night's two clock times (moon and sun, as on the Sleep window row), the
/// dial (the day's naps drawn beside the night), the legend and the verdict sentence. The dial is a watch-face bezel
/// (quarter-hour ticks, numerals every three hours) around ONE lane: the ideal window is a flat band in
/// that lane and the night slept is a solid arc down its middle, so how far the arc runs outside the band
/// IS the offset, and the centre prints it. Flat fills only: no gradients, no glow, and no icons on the dial itself.
///
/// VOCABULARY. The caption measures `sleepWindowOffsetHours` — the distance between the band and the arc
/// DRAWN — and NOT `offsetVsScheduleMinutes`, which compares the clock to the wearer's habitual schedule
/// and is what the Health card already reports. The two disagree exactly when someone keeps a consistent
/// schedule that does not suit their clock, and that is the case this dial exists to show, so captioning
/// it with the other number would contradict the picture.
///
/// ONE OFFSET, TWO READOUTS. The centre and the verdict sentence both state the offset, so both read
/// `roundedOffsetMinutes` and the same in-sync threshold; they cannot disagree.
///
/// CLOCK FORMAT. Every time on the card (numerals, the two times, the best times) follows the app's own
/// Clock format setting through `AppClock`, not the device switch alone.
///
/// Nothing here computes a metric: the window, the offset and the chronotype all come from
/// `CircadianEngine`, byte-identical with the Kotlin twin. Only the drawing is per-platform.
struct BodyClockDialCard: View {
    let estimate: CircadianEngine.PhaseEstimate
    /// The night's own bed/wake clock hours (0..<24, fractional), from the scored session.
    let actualBedHour: Double
    let actualWakeHour: Double
    /// The day's naps as (start, end) clock hours, drawn on the dial beside the night. Empty with none.
    var naps: [(start: Double, end: Double)] = []
    /// The header's top-right control (the Sleep screen's nap button). Nil draws none.
    var headerAction: AnyView? = nil

    private var nightColour: Color { StrandPalette.restLine }
    private var windowColour: Color { StrandPalette.metricCyan }

    /// The night's length, taken the long way round the clock when it crosses midnight.
    private var durationHours: Double {
        let d = (actualWakeHour - actualBedHour).truncatingRemainder(dividingBy: 24)
        return d <= 0 ? d + 24 : d
    }

    private var ideal: (bedHour: Double, wakeHour: Double)? {
        CircadianEngine.idealSleepWindow(tempMinHour: estimate.tempMinHour, durationHours: durationHours)
    }

    private var offsetHours: Double {
        CircadianEngine.sleepWindowOffsetHours(tempMinHour: estimate.tempMinHour,
                                               actualWakeHour: actualWakeHour)
    }

    /// Rounded to five minutes: the underlying phase is an activity fit, so a to-the-minute readout would
    /// imply a precision the estimate does not carry. The ONE value both offset readouts use.
    private var roundedOffsetMinutes: Int { Int((offsetHours * 60 / 5).rounded()) * 5 }

    /// Under half an hour either way reads as in sync, for the centre and the sentence alike.
    private var inSync: Bool { abs(roundedOffsetMinutes) < 30 }

    var body: some View {
        // `ideal` is nil exactly when the night's length is non-positive or a full day — the same input
        // that makes `sweep` wrap to 24 h and draw the actual arc as a complete ring. Rendering a full
        // circle with no ideal band beside it would state something false about the night, so the card
        // stands down instead. Twin of the Kotlin guard.
        if let ideal {
            NoopCard {
                VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                    header
                    times
                    ZStack {
                        dial(ideal)
                            .accessibilityElement(children: .ignore)
                            // Label only. The verdict is the caption Text below, a separate element, so
                            // giving the dial the same string as its VALUE made VoiceOver announce it twice.
                            .accessibilityLabel(Text("Body clock dial"))
                        centreReadout
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity)
                    // Square, as wide as the card: the dial grows with the screen instead of sitting in
                    // a fixed 300 pt box with empty margins either side.
                    .aspectRatio(1, contentMode: .fit)
                    legend
                    Text(alignmentText)
                        .font(StrandFont.title2)
                        .foregroundStyle(StrandPalette.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                Text("Body clock").strandOverline()
                Text("Last night against your clock")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer(minLength: NoopMetrics.space2)
            if let headerAction { headerAction }
        }
    }

    // MARK: - Times

    /// Fell asleep / woke, laid out like the Sleep screen's own window row: the moon and sun, an overline,
    /// and the time in the app's Clock format.
    private var times: some View {
        HStack(spacing: 0) {
            timeColumn(icon: "moon.zzz.fill", label: String(localized: "Asleep"), hour: actualBedHour)
            Spacer(minLength: NoopMetrics.space3)
            Rectangle().fill(StrandPalette.hairline).frame(width: 1, height: 30)
            Spacer(minLength: NoopMetrics.space3)
            timeColumn(icon: "sun.max.fill", label: String(localized: "Woke"), hour: actualWakeHour)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private func timeColumn(icon: String, label: String, hour: Double) -> some View {
        HStack(spacing: NoopMetrics.space2_5) {
            Image(systemName: icon)
                .font(StrandFont.headline)
                .foregroundStyle(StrandPalette.restColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: NoopMetrics.spaceHalf) {
                Text(label).strandOverline()
                Text(Self.clockLabel(hour: hour))
                    .font(StrandFont.number(22))
                    .foregroundStyle(StrandPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// A fractional clock hour as a time label in the app's Clock format setting (#1821). Anchored on
    /// today's midnight purely to have a `Date` to format; only the hour and minute are printed.
    static func clockLabel(hour: Double) -> String {
        let minutes: Int = Int((hour * 60).rounded())
        let midnight: Date = Calendar.current.startOfDay(for: Date())
        return AppClock.hourMinute(midnight.addingTimeInterval(TimeInterval(minutes * 60)))
    }

    // MARK: - Dial

    /// Midnight at the top, clocking round to the right — the orientation every 24 h dial uses, so the
    /// ring reads without a legend. SwiftUI's zero angle is at 3 o'clock, hence the −90.
    private func angle(_ hour: Double) -> Angle { .degrees(hour / 24 * 360 - 90) }

    /// Sweep from `from` to `to` going clockwise, always positive so an arc crossing midnight still draws.
    private func sweep(_ from: Double, _ to: Double) -> Double {
        let d = (to - from).truncatingRemainder(dividingBy: 24)
        return d <= 0 ? d + 24 : d
    }

    /// The ring geometry, resolved once. Explicitly typed and hoisted out of the drawing closure: a long
    /// `Canvas` body of inferred `CGFloat` arithmetic exceeded the Swift type-checker's budget and failed
    /// the macOS build outright, which only app-build compiles.
    ///
    /// NAMED BANDS, each a fraction of the rim so the proportions hold at any card width (#2350: fixed
    /// subtractions drove the inner bands through the centre on a narrow card). `BodyClockDialLayoutTests`
    /// asserts, from these same numbers, that no two bands overlap and the inner disc clears the centre.
    struct DialGeometry {
        let centre: CGPoint
        let rim: CGFloat
        let scale: CGFloat

        /// The rim the offsets were tuned against: a 290 pt dial, so `side / 2 - 5`.
        static let tunedRim: CGFloat = 140
        static let sixHourTick: CGFloat = 10
        static let hourTick: CGFloat = 6
        static let quarterTick: CGFloat = 3
        /// Gap between the six-hour ticks and the OUTER edge of a numeral.
        static let numeralGap: CGFloat = 3
        /// The deepest a numeral may reach, from the rim: a "12 AM" read sideways at 3 or 9 o'clock.
        static let numeralDepth: CGFloat = 43
        static let laneOuterOffset: CGFloat = 46
        static let laneInnerOffset: CGFloat = 80
        static let nightWidth: CGFloat = 16
        static let discOffset: CGFloat = 90

        init(size: CGSize) {
            let side: CGFloat = min(size.width, size.height)
            centre = CGPoint(x: size.width / 2, y: size.height / 2)
            rim = side / 2 - 5
            scale = rim / DialGeometry.tunedRim
        }

        /// Where a numeral's outer edge sits: just inside the six-hour ticks.
        var numeralOuter: CGFloat { rim - (DialGeometry.sixHourTick + DialGeometry.numeralGap) * scale }
        var laneOuter: CGFloat { rim - DialGeometry.laneOuterOffset * scale }
        var laneInner: CGFloat { rim - DialGeometry.laneInnerOffset * scale }
        var laneMid: CGFloat { (laneOuter + laneInner) / 2 }
        var laneWidth: CGFloat { laneOuter - laneInner }
        var disc: CGFloat { rim - DialGeometry.discOffset * scale }
    }

    private func dial(_ ideal: (bedHour: Double, wakeHour: Double)) -> some View {
        Canvas { ctx, size in
            let g = DialGeometry(size: size)
            drawBezel(ctx, g)
            drawNumerals(ctx, g)
            drawLane(ctx, g)
            drawWindow(ctx, g, ideal)
            drawNaps(ctx, g)
            drawNight(ctx, g)
            drawDisc(ctx, g)
        }
    }

    private func circle(_ g: DialGeometry, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: g.centre.x - r, y: g.centre.y - r, width: r * 2, height: r * 2))
    }

    private func arcPath(_ g: DialGeometry, radius: CGFloat, from: Double, to: Double) -> Path {
        let start: Angle = angle(from)
        let sweepDegrees: Double = sweep(from, to) / 24 * 360
        var p = Path()
        p.addArc(center: g.centre, radius: radius, startAngle: start,
                 endAngle: .degrees(start.degrees + sweepDegrees), clockwise: false)
        return p
    }

    private func radial(_ g: DialGeometry, hour: Double, from r0: CGFloat, to r1: CGFloat) -> Path {
        let a: Double = angle(hour).radians
        let c: CGFloat = CGFloat(cos(a))
        let s: CGFloat = CGFloat(sin(a))
        var p = Path()
        p.move(to: CGPoint(x: g.centre.x + c * r0, y: g.centre.y + s * r0))
        p.addLine(to: CGPoint(x: g.centre.x + c * r1, y: g.centre.y + s * r1))
        return p
    }

    /// The rim hairline and 96 ticks: quarter-hours faint, hours longer, every six hours longest and in
    /// the primary text colour, so midnight, 06, noon and 18 anchor the ring at a glance.
    private func drawBezel(_ ctx: GraphicsContext, _ g: DialGeometry) {
        ctx.stroke(circle(g, g.rim), with: .color(StrandPalette.hairline), lineWidth: 1)
        for i in 0..<96 {
            let hour: Double = Double(i) / 4
            let isSixHour: Bool = i % 24 == 0
            let isHour: Bool = i % 4 == 0
            let len: CGFloat = (isSixHour ? DialGeometry.sixHourTick
                                : isHour ? DialGeometry.hourTick : DialGeometry.quarterTick) * g.scale
            let tickColour: Color = isSixHour ? StrandPalette.textPrimary
                : isHour ? StrandPalette.textTertiary : StrandPalette.textTertiary.opacity(0.45)
            let width: CGFloat = isSixHour ? 2 : isHour ? 1.2 : 0.8
            ctx.stroke(radial(g, hour: hour, from: g.rim - len, to: g.rim), with: .color(tickColour),
                       style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    /// Numerals every three hours, in the app's Clock format setting. On a 12-hour clock only the six-hour
    /// marks carry AM/PM ("6 AM"); the three-hour ones read "3" and "9", placed by their neighbours, which
    /// keeps the widest label short enough to clear the lane. Each label is MEASURED and pulled inward by
    /// its own extent along the radius, so its outer edge sits just inside the ticks whatever its width.
    /// A FIXED point size, not a text
    /// style: the dial's radii do not scale with Dynamic Type, so a scaling style would grow the numerals
    /// into the ticks at accessibility sizes. Colour via the resolved text's shading, because
    /// `.foregroundStyle` on `Text` only returns `Text` from macOS 14 and this target is macOS 13.
    private func drawNumerals(_ ctx: GraphicsContext, _ g: DialGeometry) {
        let uses24: Bool = AppClock.uses24Hour
        let amPm = Self.amPm
        for step in 0..<8 {
            let hour: Int = step * 3
            let major: Bool = hour % 6 == 0
            let a: Double = angle(Double(hour)).radians
            let label: String = bodyClockHourLabel(hour, uses24Hour: uses24, withPeriod: major,
                                                   amSymbol: amPm.am, pmSymbol: amPm.pm)
            var numeral = ctx.resolve(
                Text(label).font(.system(size: major ? 11 : 10, weight: major ? .semibold : .medium,
                                         design: .rounded)))
            numeral.shading = .color(major ? StrandPalette.textPrimary : StrandPalette.textTertiary)
            let box: CGSize = numeral.measure(in: CGSize(width: 80, height: 30))
            let c: CGFloat = CGFloat(cos(a))
            let s: CGFloat = CGFloat(sin(a))
            let extent: CGFloat = abs(c) * box.width / 2 + abs(s) * box.height / 2
            let r: CGFloat = g.numeralOuter - extent
            ctx.draw(numeral, at: CGPoint(x: g.centre.x + c * r, y: g.centre.y + s * r), anchor: .center)
        }
    }

    /// The full-day lane both arcs live in, so the window and the night read as portions of one day.
    private func drawLane(_ ctx: GraphicsContext, _ g: DialGeometry) {
        ctx.stroke(circle(g, g.laneMid), with: .color(StrandPalette.surfaceInset), lineWidth: g.laneWidth)
    }

    /// The body clock's best window: a flat band filling the lane, with a solid hairline at each end so
    /// its start and finish are exact. Flat, no gradient or glow.
    private func drawWindow(_ ctx: GraphicsContext, _ g: DialGeometry,
                            _ ideal: (bedHour: Double, wakeHour: Double)) {
        ctx.stroke(arcPath(g, radius: g.laneMid, from: ideal.bedHour, to: ideal.wakeHour),
                   with: .color(windowColour.opacity(0.28)),
                   style: StrokeStyle(lineWidth: g.laneWidth, lineCap: .butt))
        for hour in [ideal.bedHour, ideal.wakeHour] {
            ctx.stroke(radial(g, hour: hour, from: g.laneInner, to: g.laneOuter),
                       with: .color(windowColour), lineWidth: 2)
        }
    }

    /// The night slept: one solid arc down the middle of the lane, round-capped.
    private func drawNight(_ ctx: GraphicsContext, _ g: DialGeometry) {
        ctx.stroke(arcPath(g, radius: g.laneMid, from: actualBedHour, to: actualWakeHour),
                   with: .color(nightColour),
                   style: StrokeStyle(lineWidth: DialGeometry.nightWidth * g.scale, lineCap: .round))
    }

    /// The day's naps: thinner arcs down the same lane, in a lighter shade of the night's colour.
    private func drawNaps(_ ctx: GraphicsContext, _ g: DialGeometry) {
        for nap in naps {
            ctx.stroke(arcPath(g, radius: g.laneMid, from: nap.start, to: nap.end),
                       with: .color(napColour),
                       style: StrokeStyle(lineWidth: DialGeometry.nightWidth * 0.6 * g.scale, lineCap: .round))
        }
    }

    private var napColour: Color { nightColour.opacity(0.55) }

    /// The centre disc's hairline, which frames the readout.
    private func drawDisc(_ ctx: GraphicsContext, _ g: DialGeometry) {
        ctx.stroke(circle(g, g.disc), with: .color(StrandPalette.hairline), lineWidth: 1)
    }

    /// Late / early by how much, and the night's length. Fixed point sizes for the reason the numerals
    /// give: the disc does not grow with Dynamic Type.
    private var centreReadout: some View {
        VStack(spacing: NoopMetrics.spaceHalf) {
            if inSync {
                Text("On time")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(windowColour)
            } else {
                Text(roundedOffsetMinutes > 0 ? String(localized: "Late") : String(localized: "Early"))
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(StrandFont.overlineTracking)
                    .textCase(.uppercase)
                    .foregroundStyle(StrandPalette.textTertiary)
                Text((roundedOffsetMinutes > 0 ? "+" : "−") + Self.durationText(minutes: abs(roundedOffsetMinutes)))
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(StrandPalette.statusWarning)
            }
            Text(String(localized: "\(Self.durationText(minutes: Int((durationHours * 60).rounded()))) asleep"))
                .font(.system(size: 12))
                .foregroundStyle(StrandPalette.textTertiary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: 96)
    }

    /// "7h 15m" / "45m", the format the Sleep screen uses for durations.
    static func durationText(minutes: Int) -> String {
        let m = max(0, minutes)
        if m < 60 { return String(localized: "\(m)m") }
        return String(localized: "\(m / 60)h \(m % 60)m")
    }

    /// The locale's AM / PM words, for the 12-hour numerals.
    static var amPm: (am: String, pm: String) {
        let f = DateFormatter()
        f.locale = AppClock.activeLocale
        return (f.amSymbol, f.pmSymbol)
    }

    // MARK: - Legend and caption

    /// Which mark is which. Swatches drawn in the same treatment as the dial (solid night, flat band with
    /// end hairlines) so the mapping cannot drift from the drawing.
    private var legend: some View {
        HStack(spacing: NoopMetrics.space4_5) {
            HStack(spacing: NoopMetrics.space1_5) {
                Capsule().fill(nightColour).frame(width: 18, height: 6)
                Text("Last night").font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
            }
            if !naps.isEmpty {
                HStack(spacing: NoopMetrics.space1_5) {
                    Capsule().fill(napColour).frame(width: 18, height: 4)
                    Text("Naps").font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
                }
            }
            HStack(spacing: NoopMetrics.space1_5) {
                Rectangle().fill(windowColour.opacity(0.28)).frame(width: 18, height: 10)
                    .overlay(alignment: .leading) { Rectangle().fill(windowColour).frame(width: 2) }
                    .overlay(alignment: .trailing) { Rectangle().fill(windowColour).frame(width: 2) }
                Text("Your clock").font(StrandFont.footnote).foregroundStyle(StrandPalette.textTertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)   // the caption below already states the comparison in words
    }

    /// The verdict, from the same rounded offset as the centre so the two cannot disagree.
    private var alignmentText: String {
        if inSync { return String(localized: "In sync with your body clock") }
        let amount = Self.durationText(minutes: abs(roundedOffsetMinutes))
        return roundedOffsetMinutes > 0
            ? String(localized: "\(amount) later than your body clock")
            : String(localized: "\(amount) earlier than your body clock")
    }

}

/// One dial numeral in the wearer's clock format: "06" on a 24-hour clock, "6 AM" on a 12-hour one
/// (midnight and noon read "12"), or a bare "3" when `withPeriod` is false. Twin of the Android
/// `bodyClockHourLabel`.
func bodyClockHourLabel(_ hour: Int, uses24Hour: Bool, withPeriod: Bool = true,
                        amSymbol: String, pmSymbol: String) -> String {
    if uses24Hour { return String(format: "%02d", hour) }
    let h12 = hour % 12 == 0 ? 12 : hour % 12
    return withPeriod ? "\(h12) \(hour < 12 ? amSymbol : pmSymbol)" : "\(h12)"
}
