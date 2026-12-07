import SwiftUI
import StrandAnalytics
import StrandDesign

/// A 24 h dial comparing the night actually slept against the chronotype-ideal window (#1680).
///
/// Two concentric arcs on one ring: the outer is where the body clock wanted the night, the inner is
/// where it happened. Overlap is the whole message — the card exists so "was last night's timing right"
/// is answerable at a glance, which the existing text-only `BodyClockCard` on Health cannot do.
///
/// VOCABULARY. The caption measures `sleepWindowOffsetHours` — the distance between the two ARCS DRAWN —
/// and NOT `offsetVsScheduleMinutes`, which compares the clock to the wearer's habitual schedule and is
/// what the Health card already reports. The two disagree exactly when someone keeps a consistent
/// schedule that does not suit their clock, and that is the case this dial exists to show, so captioning
/// it with the other number would contradict the picture.
///
/// Nothing here computes a metric: the window, the offset and the chronotype all come from
/// `CircadianEngine`, byte-identical with the Kotlin twin. Only the drawing is per-platform.
struct BodyClockDialCard: View {
    let estimate: CircadianEngine.PhaseEstimate
    /// The night's own bed/wake clock hours (0..<24, fractional), from the scored session.
    let actualBedHour: Double
    let actualWakeHour: Double

    // One hue for both arcs, told apart by dash and weight rather than by a second colour. Two blues
    // competed with the background image; a single legible one plus a dashed, lighter reference does not.
    private var hue: Color { StrandPalette.restLine }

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

    var body: some View {
        // `ideal` is nil exactly when the night's length is non-positive or a full day — the same input
        // that makes `sweep` wrap to 24 h and draw the actual arc as a complete ring. Rendering a full
        // circle with no ideal arc beside it would state something false about the night, so the card
        // stands down instead. Twin of the Kotlin guard.
        if ideal != nil {
            NoopCard(tint: hue) {
                VStack(alignment: .leading, spacing: NoopMetrics.gap) {
                    header
                    timesRow
                    dial
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        // Label only. The verdict is the caption Text below, a separate element, so giving
                        // the dial the same string as its VALUE made VoiceOver announce it twice.
                        .accessibilityLabel(Text("Body clock dial"))
                    // The night's length, large and centred under the dial, then the verdict beneath it.
                    VStack(spacing: 4) {
                        Text(durationLabel)
                            .font(StrandFont.number(28, weight: .bold))
                            .foregroundStyle(StrandPalette.textPrimary)
                        Text(alignmentText)
                            .font(StrandFont.subhead)
                            .foregroundStyle(StrandPalette.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        if let chronotype = CircadianEngine.chronotype(estimate) {
                            Text(chronotypeText(chronotype))
                                .font(StrandFont.footnote)
                                .foregroundStyle(StrandPalette.textTertiary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    legend
                }
            }
            .accessibilityElement(children: .contain)
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Body clock").strandOverline()
                Text("Last night against your clock")
                    .font(StrandFont.footnote)
                    .foregroundStyle(StrandPalette.textTertiary)
            }
            Spacer()
        }
    }

    /// Bedtime and wake, large, above the dial: the two clock times the capsule on the ring spans, so the
    /// picture can be read without counting ticks.
    private var timesRow: some View {
        HStack(alignment: .top, spacing: 0) {
            timeColumn(icon: "bed.double.fill", title: String(localized: "Bedtime"), hour: actualBedHour)
            timeColumn(icon: "alarm.fill", title: String(localized: "Wake"), hour: actualWakeHour)
        }
    }

    private func timeColumn(icon: String, title: String, hour: Double) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(StrandFont.footnote).foregroundStyle(hue)
                Text(title).strandOverline()
            }
            Text(bodyClockTimeLabel(hour, uses24Hour: Self.systemUses24Hour,
                                    amSymbol: Self.amPm.am, pmSymbol: Self.amPm.pm))
                .font(StrandFont.number(30, weight: .bold))
                .foregroundStyle(StrandPalette.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// The night's length as "7h 25m", the format the rest of the Sleep screen uses.
    private var durationLabel: String {
        let m = max(0, Int((durationHours * 60).rounded()))
        return String(localized: "\(m / 60)h \(m % 60)m")
    }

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
    /// the macOS build outright ("unable to type-check this expression in reasonable time"), which only
    /// app-build compiles — the same trap `DevicesView`'s gates hit.
    ///
    /// The radii are NAMED BANDS, outermost first: a thick day TRACK holding the night CAPSULE, the dashed
    /// REFERENCE arc just inside it, then the clock FACE with its tick band, numerals and the night/day
    /// glyphs. `BodyClockDialLayoutTests` asserts the bands cannot overlap (#2350), which is the part of
    /// "does this look right" that arithmetic can actually settle.
    private struct DialGeometry {
        let centre: CGPoint
        /// The rim relative to the tuned one; every band and glyph scales with it.
        let scale: CGFloat
        let trackOuter: CGFloat
        let ring: CGFloat
        let reference: CGFloat
        let face: CGFloat
        let numeralRadius: CGFloat
        let glyphRadius: CGFloat

        /// The rim the bands were tuned against (a 320 pt dial, `side / 2 - 4` on a phone), and the
        /// widths. Shared with the Kotlin twin verbatim.
        static let tunedRim: CGFloat = 150
        static let trackWidth: CGFloat = 44
        static let capsuleWidth: CGFloat = 32
        static let stripeHalf: CGFloat = 7
        static let referenceWidth: CGFloat = 5
        static let capsuleGlyph: CGFloat = 16
        static let faceGlyph: CGFloat = 18
        static let numeral: CGFloat = 15
        static let hourTick: CGFloat = 8
        static let cardinalTick: CGFloat = 10
        static let quarterTick: CGFloat = 3

        /// The band offsets are a FRACTION of the available radius, not fixed subtractions, so a narrow
        /// card keeps the tuned proportions instead of driving the inner bands through the centre.
        init(size: CGSize) {
            let side: CGFloat = min(size.width, size.height)
            centre = CGPoint(x: size.width / 2, y: size.height / 2)
            let rim: CGFloat = side / 2 - 4
            let scale: CGFloat = rim / DialGeometry.tunedRim
            self.scale = scale
            trackOuter = rim
            ring = rim - 22 * scale
            reference = rim - 50 * scale
            face = rim - 58 * scale
            numeralRadius = rim - 84 * scale
            glyphRadius = rim - 108 * scale
        }
    }

    private var dial: some View {
        Canvas { ctx, size in
            let g = DialGeometry(size: size)
            drawTrack(ctx, g)
            drawFace(ctx, g)
            drawTicks(ctx, g)
            drawHourLabels(ctx, g)
            drawFaceGlyphs(ctx, g)
            drawReference(ctx, g)
            drawNightCapsule(ctx, g)
        }
        // 2026-12: 320 (was 260), sized like a phone's sleep-schedule dial.
        .frame(height: 320)
    }

    private func circle(_ g: DialGeometry, _ r: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: g.centre.x - r, y: g.centre.y - r, width: r * 2, height: r * 2))
    }

    private func point(_ g: DialGeometry, hour: Double, radius: CGFloat) -> CGPoint {
        let a: Double = angle(hour).radians
        return CGPoint(x: g.centre.x + CGFloat(cos(a)) * radius, y: g.centre.y + CGFloat(sin(a)) * radius)
    }

    /// The whole day as a thick, recessed ring: the night capsule rides in it, so the picture reads as
    /// "this slice of the day", the same idiom a phone's sleep-schedule dial uses.
    private func drawTrack(_ ctx: GraphicsContext, _ g: DialGeometry) {
        ctx.stroke(circle(g, g.ring), with: .color(StrandPalette.surfaceInset),
                   lineWidth: DialGeometry.trackWidth * g.scale)
    }

    /// The clock face: a raised disc inside the track, with a soft shadow so it sits above the ring.
    private func drawFace(_ ctx: GraphicsContext, _ g: DialGeometry) {
        var shadowed = ctx
        shadowed.addFilter(.shadow(color: .black.opacity(0.18), radius: 6 * g.scale, x: 0, y: 2 * g.scale))
        shadowed.fill(circle(g, g.face), with: .color(StrandPalette.surfaceRaised))
    }

    /// A tick every quarter hour, longer at each hour and longest at the four cardinal hours, so a time
    /// can be read to the quarter against the capsule's ends.
    private func drawTicks(_ ctx: GraphicsContext, _ g: DialGeometry) {
        let outer: CGFloat = g.face - 4 * g.scale
        for q in 0..<96 {
            let hour: Double = Double(q) / 4
            let isHour: Bool = q % 4 == 0
            let isCardinal: Bool = q % 24 == 0
            let len: CGFloat = (isCardinal ? DialGeometry.cardinalTick
                                : isHour ? DialGeometry.hourTick : DialGeometry.quarterTick) * g.scale
            var p = Path()
            p.move(to: point(g, hour: hour, radius: outer - len))
            p.addLine(to: point(g, hour: hour, radius: outer))
            let tint: Color = isCardinal ? StrandPalette.textSecondary
                : StrandPalette.textTertiary.opacity(isHour ? 0.7 : 0.4)
            ctx.stroke(p, with: .color(tint), lineWidth: (isHour ? 1.5 : 1) * g.scale)
        }
    }

    /// Numerals every two hours in the wearer's clock format: the four cardinal hours (00, 06, 12, 18)
    /// bold, the rest lighter. A readable time was the point of #2350 — the caption claims a night is
    /// "2.6 h later than your body clock", and the picture has to be checkable against that.
    private func drawHourLabels(_ ctx: GraphicsContext, _ g: DialGeometry) {
        for h in stride(from: 0, to: 24, by: 2) {
            let isCardinal: Bool = h % 6 == 0
            let text: String = bodyClockHourLabel(h, uses24Hour: Self.systemUses24Hour)
            // A FIXED point size scaled with the dial, never a Dynamic Type text style: the numerals sit
            // in a fixed-radius band, and a style would grow them into the ticks at large text sizes.
            // Colour via the RESOLVED text's shading: `.foregroundStyle` on a `Text` only returns `Text`
            // from macOS 14, and this target is macOS 13.
            var numeral = ctx.resolve(
                Text(text).font(.system(size: DialGeometry.numeral * g.scale,
                                        weight: isCardinal ? .semibold : .regular, design: .rounded)))
            numeral.shading = .color(isCardinal ? StrandPalette.textPrimary : StrandPalette.textTertiary)
            ctx.draw(numeral, at: point(g, hour: Double(h), radius: g.numeralRadius), anchor: .center)
        }
    }

    /// Sparkles under midnight and a sun above noon, so night and day read at a glance.
    private func drawFaceGlyphs(_ ctx: GraphicsContext, _ g: DialGeometry) {
        let size: CGFloat = DialGeometry.faceGlyph * g.scale
        for (symbol, hour, tint) in [("sparkles", 0.0, hue), ("sun.max.fill", 12.0, StrandPalette.metricAmber)] {
            var image = ctx.resolve(Image(systemName: symbol))
            image.shading = .color(tint)
            let c: CGPoint = point(g, hour: hour, radius: g.glyphRadius)
            ctx.draw(image, in: CGRect(x: c.x - size / 2, y: c.y - size / 2, width: size, height: size))
        }
    }

    /// The chronotype-ideal window as a dashed arc just inside the track. BUTT caps: a round cap adds
    /// lineWidth/2 at EACH end of EVERY dash and can close the gaps into a line that looks solid while
    /// claiming to be dashed. Each dash is LONGER than the stroke is wide, or it reads as a radial hash.
    private func drawReference(_ ctx: GraphicsContext, _ g: DialGeometry) {
        guard let ideal else { return }
        ctx.stroke(arcPath(g, radius: g.reference, from: ideal.bedHour, to: ideal.wakeHour),
                   with: .color(hue.opacity(0.7)),
                   style: StrokeStyle(lineWidth: DialGeometry.referenceWidth * g.scale, lineCap: .butt,
                                      dash: [10 * g.scale, 8 * g.scale]))
    }

    private func arcPath(_ g: DialGeometry, radius: CGFloat, from: Double, to: Double) -> Path {
        let startAngle: Angle = angle(from)
        let sweepDegrees: Double = sweep(from, to) / 24 * 360
        var p = Path()
        p.addArc(center: g.centre, radius: radius, startAngle: startAngle,
                 endAngle: .degrees(startAngle.degrees + sweepDegrees), clockwise: false)
        return p
    }

    /// Last night as a raised capsule riding in the track, from bedtime to wake: round ends holding a bed
    /// at ONSET and an alarm at WAKE (so the two ends cannot be confused), and a fine stripe every ten
    /// minutes between them. The capsule's ends are the times in the header row above.
    private func drawNightCapsule(_ ctx: GraphicsContext, _ g: DialGeometry) {
        let width: CGFloat = DialGeometry.capsuleWidth * g.scale
        let path: Path = arcPath(g, radius: g.ring, from: actualBedHour, to: actualWakeHour)
        var shadowed = ctx
        shadowed.addFilter(.shadow(color: .black.opacity(0.22), radius: 4 * g.scale, x: 0, y: 2 * g.scale))
        shadowed.stroke(path, with: .color(StrandPalette.surfaceRaised),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
        ctx.stroke(path, with: .color(hue.opacity(0.28)), style: StrokeStyle(lineWidth: width, lineCap: .round))

        // Stripes, kept clear of the two glyph ends.
        let span: Double = sweep(actualBedHour, actualWakeHour)
        let clearHours: Double = Double((DialGeometry.capsuleGlyph * g.scale + 6) / g.ring) / (2 * .pi) * 24
        let half: CGFloat = DialGeometry.stripeHalf * g.scale
        var t: Double = clearHours
        while t <= span - clearHours {
            let hour: Double = actualBedHour + t
            var p = Path()
            p.move(to: point(g, hour: hour, radius: g.ring - half))
            p.addLine(to: point(g, hour: hour, radius: g.ring + half))
            ctx.stroke(p, with: .color(hue.opacity(0.55)),
                       style: StrokeStyle(lineWidth: 2 * g.scale, lineCap: .round))
            t += 10.0 / 60
        }

        let glyph: CGFloat = DialGeometry.capsuleGlyph * g.scale
        for (symbol, hour) in [("bed.double.fill", actualBedHour), ("alarm.fill", actualWakeHour)] {
            var image = ctx.resolve(Image(systemName: symbol))
            image.shading = .color(hue)
            let c: CGPoint = point(g, hour: hour, radius: g.ring)
            ctx.draw(image, in: CGRect(x: c.x - glyph / 2, y: c.y - glyph / 2, width: glyph, height: glyph))
        }
    }

    /// Whether the system clock is set to 24-hour time. The "j" template resolves to the wearer's hour
    /// cycle, including the iOS 24-Hour Time switch, so an "a" (AM/PM) in it means a 12-hour clock.
    static var systemUses24Hour: Bool {
        !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
    }

    /// The locale's AM / PM words, for the 12-hour numerals.
    static var amPm: (am: String, pm: String) {
        let f = DateFormatter()
        f.locale = .current
        return (f.amSymbol, f.pmSymbol)
    }

    /// Which arc is which. Without this the card shows two bands and no way to tell them apart —
    /// "outer means ideal" is an arbitrary choice, not something a reader can infer. The swatches are
    /// drawn with the SAME stroke style as the arcs so the mapping cannot drift apart from the drawing.
    private var legend: some View {
        HStack(spacing: 14) {
            legendItem(colour: hue, dashed: false, label: String(localized: "Last night"))
            legendItem(colour: hue.opacity(0.7), dashed: true,
                       label: String(localized: "Your clock"))
        }
        .frame(maxWidth: .infinity)
        .accessibilityHidden(true)   // the caption below already states the comparison in words
    }

    private func legendItem(colour: Color, dashed: Bool, label: String) -> some View {
        HStack(spacing: 5) {
            Canvas { ctx, size in
                var p = Path()
                p.move(to: CGPoint(x: 0, y: size.height / 2))
                p.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                ctx.stroke(p, with: .color(colour),
                           style: StrokeStyle(lineWidth: 3, lineCap: dashed ? .butt : .round,
                                              dash: dashed ? [2, 3] : []))
            }
            .frame(width: 18, height: 4)
            Text(label)
                .font(StrandFont.footnote)
                .foregroundStyle(StrandPalette.textTertiary)
        }
    }

    /// Rounded to five minutes: the underlying phase is an activity fit, so a to-the-minute caption would
    /// imply a precision the estimate does not carry.
    private var alignmentText: String {
        let minutes = Int((offsetHours * 60 / 5).rounded()) * 5
        if abs(minutes) < 30 { return String(localized: "In sync with your body clock") }
        let hours = abs(Double(minutes)) / 60
        // Locale-formatted, NOT String(format:). That is C-locale, so it prints "1.5 h" for a German
        // reader while the Android twin's String.format prints "1,5 h" from the default locale — the two
        // platforms disagreeing on a decimal separator in the same sentence.
        let amount = hours >= 1
            ? "\(hours.formatted(.number.precision(.fractionLength(1)))) h"
            : "\(abs(minutes)) min"
        return minutes > 0
            ? String(localized: "\(amount) later than your body clock")
            : String(localized: "\(amount) earlier than your body clock")
    }

    private func chronotypeText(_ c: CircadianEngine.Chronotype) -> String {
        switch c {
        case .morning:      return String(localized: "Morning type")
        case .intermediate: return String(localized: "Intermediate type")
        case .evening:      return String(localized: "Evening type")
        }
    }
}

/// One dial numeral in the wearer's clock format: "06" on a 24-hour clock, a bare "6" on a 12-hour one
/// (midnight and noon read "12"). No AM/PM suffix: "6 AM" is twice as wide and would run into the ticks,
/// and the sparkles at midnight and the sun at noon already say which half of the day a numeral is in.
/// Twin of the Android `bodyClockHourLabel`.
func bodyClockHourLabel(_ hour: Int, uses24Hour: Bool) -> String {
    if uses24Hour { return String(format: "%02d", hour) }
    return "\(hour % 12 == 0 ? 12 : hour % 12)"
}

/// A fractional clock hour as "22:05" on a 24-hour clock or "10:05 PM" on a 12-hour one, rounded to the
/// minute. Twin of the Android `bodyClockTimeLabel`.
func bodyClockTimeLabel(_ hour: Double, uses24Hour: Bool, amSymbol: String, pmSymbol: String) -> String {
    let total = ((Int((hour * 60).rounded()) % 1440) + 1440) % 1440
    let h = total / 60
    let m = total % 60
    if uses24Hour { return String(format: "%02d:%02d", h, m) }
    let h12 = h % 12 == 0 ? 12 : h % 12
    return String(format: "%d:%02d", h12, m) + " " + (h < 12 ? amSymbol : pmSymbol)
}
