import SwiftUI

/// The Fitness tab's own colours and measures. They belong to this tab only: the rest of the app keeps
/// `StrandPalette` and `NoopMetrics`. In dark mode the surfaces and text fall back to the app's own, and
/// the data colours stay as they are. Twin of Android's `FitnessStyle` (com.noop.ui).
public enum FitnessStyle {
    public static let page = Color(light: "#F6F8FC", dark: "#1F2023")
    public static let card = Color(light: "#FFFFFF", dark: "#33353C")
    public static let border = Color(light: "#E6E7EA", dark: "#FFFFFF1F")
    public static let divider = Color(light: "#E1E2E5", dark: "#FFFFFF1F")
    public static let controlFill = Color(light: "#EFEFF2", dark: "#3F4149")
    public static let textPrimary = Color(light: "#212325", dark: "#F4F6F8")
    public static let textSecondary = Color(light: "#5C5D60", dark: "#C3C4CA")
    public static let textTertiary = Color(light: "#8E8E93", dark: "#9496A0")

    /// Unfilled wheel rings, focus bars.
    public static let track = Color(light: "#F3F6F6", dark: "#3F4149")

    // Calendar cells.
    public static let restDay = Color(light: "#C5C5C5", dark: "#5A5D66")
    public static let futureDay = Color(light: "#E5E5E5", dark: "#44464E")
    public static let outsideDay = Color(light: "#F2F4F4", dark: "#3A3C43")
    public static let one = Color(hex: "#A4DD5D")
    public static let two = Color(hex: "#64C08F")
    public static let many = Color(hex: "#04AAC4")
    public static let today = Color(hex: "#1278D2")

    // Chart lines.
    public static let lineStart = Color(hex: "#FFC05C")
    public static let lineEnd = Color(hex: "#F9688F")
    public static let previousLine = Color(light: "#C9C5C9", dark: "#7D7F88")
    public static let above = Color(hex: "#FAA627")
    public static let within = Color(hex: "#66C090")
    public static let below = Color(hex: "#9DB4F7")
    public static let band = Color(light: "#E4F6EA", dark: "#3A4A44")
    public static let purple = Color(hex: "#A18FF4")
    public static let pink = Color(hex: "#F066A2")
    public static let teal = Color(hex: "#62BAB4")
    public static let focusStart = Color(hex: "#7EDEDE")
    public static let focusEnd = Color(hex: "#60D8E8")
    public static let stepStart = Color(hex: "#AED8D4")
    public static let stepEnd = Color(hex: "#5B9BF5")

    // The wheel: value text and fills by ring level.
    static let yellow = Color(hex: "#FFC700")
    static let yellowText = Color(hex: "#F6C60A")
    static let greenText = Color(hex: "#84CC20")
    static let greenTint = Color(light: "#D9F0BC", dark: "#5B7340")
    static let tealTints = [Color(light: "#CDEAE6", dark: "#3F5B5C"), Color(light: "#B4DEDA", dark: "#4D7575"),
                            Color(light: "#90D2CC", dark: "#5E9695")]
    static let tealDeep = Color(hex: "#54BABA")

    // The lifting screens.
    public static let sheet = Color(light: "#F8F7FC", dark: "#1F2023")
    public static let sheetCool = Color(light: "#DEE9F3", dark: "#1C2733")
    public static let sheetWarm = Color(light: "#F9E3D6", dark: "#33241D")
    public static let sheetGold = Color(light: "#FBEBDB", dark: "#2E271D")
    /// The page under white cards on a white sheet. Dark keeps the sheet's own colour, or the cards would vanish.
    public static let sheetPlain = Color(light: "#FFFFFF", dark: "#1F2023")
    public static let cardEdge = Color(light: "#20204012", dark: "#FFFFFF14")
    public static let cardBack = Color(light: "#FFFFFF99", dark: "#33353C99")
    public static let glass = Color(light: "#FFFFFF73", dark: "#33353CB3")
    public static let inputFill = Color(light: "#F5F5F6", dark: "#34363D")
    public static let solid = Color(light: "#212325", dark: "#F2F2F5")
    public static let onSolid = Color(light: "#FFFFFF", dark: "#17181B")
    public static let doneFill = Color(light: "#DDEEE5", dark: "#26382F")
    public static let doneText = Color(hex: "#7CC492")
    public static let finishFill = Color(light: "#F5DED6", dark: "#46302A")
    public static let finishText = Color(hex: "#E0744A")
    public static let superset = Color(hex: "#5E97DB")
    public static let warmup = Color(hex: "#F5A742")
    public static let danger = Color(hex: "#E5533D")
    /// The tile behind an exercise picture stays light in dark mode: the pictures are drawn for a light page.
    public static let pictureFill = Color(light: "#FFFFFF", dark: "#E9EAEE")
    public static let lift = Color(light: "#20304026", dark: "#00000000")
    public static let dialTrack = Color(light: "#EAEAEC", dark: "#3F4149")
    public static let ringTrack = Color(light: "#F0F0F2", dark: "#3F4149")
    public static let confetti = ["#F7B5C4", "#BFD3F7", "#F9DC9C", "#BDE5CF", "#D5C3F2", "#F9C6A5"].map { Color(hex: $0) }

    /// Blue at 1, yellow in the middle, orange and then red at 10.
    public static func effortColor(_ effort: Double) -> Color {
        let stops: [(at: Double, rgb: [Double])] = [
            (1, [157, 180, 247]), (3, [245, 220, 140]), (5, [251, 192, 105]), (6, [250, 165, 102]),
            (8, [245, 128, 90]), (10, [229, 83, 61]),
        ]
        let next = max(1, stops.firstIndex { $0.at >= effort } ?? stops.count - 1)
        let a = stops[next - 1], b = stops[next]
        let t = min(1, max(0, (effort - a.at) / (b.at - a.at)))
        let mix = (0..<3).map { (a.rgb[$0] + (b.rgb[$0] - a.rgb[$0]) * t) / 255 }
        return Color(red: mix[0], green: mix[1], blue: mix[2])
    }

    /// The grey line under a name, and the labels beside numbers.
    public static let detail = StrandFont.number(14, weight: .medium)

    public static let cardRadius: CGFloat = 16
    public static let cardPadding: CGFloat = 15
    public static let pagePadding: CGFloat = 20
    public static let cardGap: CGFloat = 8
    public static let sectionGap: CGFloat = 32
    public static let controlSize: CGFloat = 32
    public static let controlRadius: CGFloat = 9
    public static let wheelRadius: CGFloat = 79
    /// The height of a template tile and of the "see more" tile beside it.
    public static let tileHeight: CGFloat = 119

    /// The colour of a wheel label for how many rings its sector fills.
    public static func levelColor(_ level: Int) -> Color {
        switch level {
        case ..<1: return textTertiary
        case 1: return yellowText
        case 2: return greenText
        default: return teal
        }
    }
}

public extension View {
    /// The tab's white card: a soft lift in light mode, flat in dark.
    func fitnessCard(padding: CGFloat = FitnessStyle.cardPadding) -> some View {
        let shape = RoundedRectangle(cornerRadius: FitnessStyle.cardRadius, style: .continuous)
        return self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FitnessStyle.card, in: shape)
            .clipShape(shape)
            .shadow(color: Color(light: "#20304014", dark: "#00000000"), radius: 4, y: 1)
            .shadow(color: Color(light: "#2030401A", dark: "#00000000"), radius: 0.8)
            .contentShape(shape)
    }

    /// The soft lift the lifting screens' cards and floating buttons share. Nothing in dark.
    func fitnessLift(radius: CGFloat, y: CGFloat) -> some View {
        shadow(color: FitnessStyle.lift, radius: radius, y: y)
    }

    /// The colour a number throws around itself on the effort dial.
    func fitnessGlow(_ color: Color) -> some View { shadow(color: color.opacity(0.55), radius: 17) }

    /// A small control's surface: a bordered white square (the header's "+"), or a plain grey disc.
    func fitnessControl(outlined: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: outlined ? FitnessStyle.controlRadius : FitnessStyle.controlSize / 2,
                                     style: .continuous)
        return self
            .font(StrandFont.subhead.weight(.medium))
            .foregroundStyle(outlined ? FitnessStyle.textPrimary : FitnessStyle.textSecondary)
            .frame(width: FitnessStyle.controlSize, height: FitnessStyle.controlSize)
            .background(outlined ? FitnessStyle.card : FitnessStyle.controlFill, in: shape)
            .overlay { if outlined { shape.strokeBorder(FitnessStyle.border) } }
            .contentShape(shape)
    }
}

// MARK: - Calendar

/// One day of the calendar: a small rounded bar, lit with a halo when something happened on it.
public struct FitnessDayCell: View {
    let color: Color
    let isLit: Bool
    let isToday: Bool

    public init(color: Color, isLit: Bool, isToday: Bool) {
        self.color = color; self.isLit = isLit; self.isToday = isToday
    }

    public var body: some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(color)
            .frame(width: 15, height: 7)
            .shadow(color: isLit ? color.opacity(0.55) : .clear, radius: 2.5)
            .overlay {
                if isToday {
                    RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                        .strokeBorder(FitnessStyle.today, lineWidth: 1)
                        .padding(-2.5)
                }
            }
            .overlay(alignment: .topTrailing) {
                if isToday {
                    Circle().fill(FitnessStyle.stepEnd)
                        .frame(width: 4.8, height: 4.8)
                        .padding(0.8)
                        .background(FitnessStyle.card, in: Circle())
                        .offset(x: 4.5, y: -4.5)
                }
            }
    }
}

// MARK: - Lines

private extension GraphicsContext {
    static func line(_ width: CGFloat = 2) -> StrokeStyle {
        StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
    }

    /// A line's last point: a soft glow, a white ring and a solid centre.
    func endDot(at p: CGPoint, color: Color, radius r: CGFloat = 3.6) {
        func disc(_ k: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r * k, y: p.y - r * k, width: r * k * 2, height: r * k * 2)) }
        fill(disc(3.2), with: .radialGradient(Gradient(colors: [color.opacity(0.45), color.opacity(0)]),
                                              center: p, startRadius: 0, endRadius: r * 3.2))
        fill(disc(1.45), with: .color(FitnessStyle.card))
        fill(disc(1), with: .color(color))
    }
}

private func linePath(_ points: [CGPoint]) -> Path {
    Path { path in
        guard let first = points.first else { return }
        path.move(to: first)
        for p in points.dropFirst() { path.addLine(to: p) }
    }
}

/// `points` closed down to `bottom`, for the fade under a line.
private func areaPath(_ points: [CGPoint], bottom: CGFloat) -> Path {
    var path = linePath(points)
    if let first = points.first, let last = points.last {
        path.addLine(to: CGPoint(x: last.x, y: bottom))
        path.addLine(to: CGPoint(x: first.x, y: bottom))
        path.closeSubpath()
    }
    return path
}

/// A running total over the total of the period before it, with a ring on each active day.
public struct FitnessTotalChart: View {
    let current: [Double]
    let previous: [Double]
    let top: Double
    let active: [Int]

    public init(current: [Double], previous: [Double], top: Double, active: [Int]) {
        self.current = current; self.previous = previous; self.top = max(top, 1); self.active = active
    }

    public var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 5
            let w = size.width - inset * 2, h = size.height - inset * 2
            func place(_ values: [Double]) -> [CGPoint] {
                values.enumerated().map { i, v in
                    CGPoint(x: inset + w * CGFloat(i) / CGFloat(max(values.count - 1, 1)),
                            y: inset + h * CGFloat(1 - v / top))
                }
            }
            if previous.count > 1 {
                context.stroke(linePath(place(previous)), with: .color(FitnessStyle.previousLine), style: GraphicsContext.line())
            }
            let line = place(current)
            guard line.count > 1, let last = line.last else { return }
            context.fill(areaPath(line, bottom: size.height), with: .linearGradient(
                Gradient(colors: [FitnessStyle.lineEnd.opacity(0.20), FitnessStyle.lineEnd.opacity(0.04)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            let along = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [FitnessStyle.lineStart, FitnessStyle.lineEnd]),
                startPoint: CGPoint(x: inset, y: 0), endPoint: CGPoint(x: inset + w * 0.6, y: 0))
            context.stroke(linePath(line), with: along, style: GraphicsContext.line(2.2))
            for i in active where i < line.count - 1 {
                let ring = Path(ellipseIn: CGRect(x: line[i].x - 2.9, y: line[i].y - 2.9, width: 5.8, height: 5.8))
                context.fill(ring, with: .color(FitnessStyle.card))
                context.stroke(ring, with: along, style: GraphicsContext.line(1.6))
            }
            context.endDot(at: last, color: FitnessStyle.lineEnd, radius: 4)
        }
    }
}

/// The day ticks under the activity chart, the labelled ones darker.
public struct FitnessTicks: View {
    let count: Int
    let marked: Set<Int>

    public init(count: Int, marked: Set<Int>) { self.count = count; self.marked = marked }

    public var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 5
            for i in 0..<count {
                let x = inset + (size.width - inset * 2) * CGFloat(i) / CGFloat(max(count - 1, 1))
                let tick = linePath([CGPoint(x: x, y: 0.5), CGPoint(x: x, y: size.height - 0.5)])
                context.stroke(tick, with: .color(marked.contains(i) ? FitnessStyle.textTertiary : FitnessStyle.divider),
                               style: GraphicsContext.line(1))
            }
        }
        .frame(height: 4)
    }
}

/// Values against a level band: 0 is the band's lower edge and 1 its upper edge. The line changes colour
/// where it crosses an edge.
public struct FitnessBandChart: View {
    /// `x` is 0…1 across the chart.
    public struct Point: Equatable {
        public let x: Double
        public let position: Double
        public init(x: Double, position: Double) { self.x = x; self.position = position }
    }
    let points: [Point]
    let dot: Color

    public init(points: [Point], dot: Color) { self.points = points; self.dot = dot }

    public var body: some View {
        Canvas { context, size in
            let inset: CGFloat = 6
            let low = min(-0.6, points.map(\.position).min() ?? 0)
            let high = max(1.6, points.map(\.position).max() ?? 1)
            func y(_ p: Double) -> CGFloat { inset + (size.height - inset * 2) * CGFloat((high - p) / (high - low)) }
            let line = points.map { CGPoint(x: inset + (size.width - inset * 2) * CGFloat($0.x), y: y($0.position)) }
            let top = y(1), bottom = y(0)
            context.fill(Path(CGRect(x: 0, y: top, width: size.width - inset, height: bottom - top)), with: .color(FitnessStyle.band))
            let path = linePath(line)
            func part(_ from: CGFloat, _ to: CGFloat, _ color: Color) {
                var clipped = context
                clipped.clip(to: Path(CGRect(x: 0, y: from, width: size.width, height: to - from)))
                clipped.stroke(path, with: .color(color), style: GraphicsContext.line())
            }
            if line.count > 1 {
                part(0, top, FitnessStyle.above)
                part(top, bottom, FitnessStyle.within)
                part(bottom, size.height, FitnessStyle.below)
            }
            if let last = line.last { context.endDot(at: last, color: dot) }
        }
    }
}

/// A plain trend line with an end dot. `usual` is a second, faint line on the same scale. `bleed` runs the
/// line to the left edge, for a card whose chart has no margin there.
public struct FitnessTrendLine: View {
    let values: [Double]
    let usual: [Double]
    let color: Color
    let dot: Color
    let fade: Bool
    let bleed: Bool

    public init(values: [Double], usual: [Double] = [], color: Color, dot: Color, fade: Bool = true, bleed: Bool = false) {
        self.values = values; self.usual = usual; self.color = color
        self.dot = dot; self.fade = fade; self.bleed = bleed
    }

    public var body: some View {
        Canvas { context, size in
            let all = values + usual
            guard let low = all.min(), let high = all.max() else { return }
            let range = high > low ? high - low : 1
            let inset: CGFloat = 8
            let left: CGFloat = bleed ? 0 : 2
            let w = size.width - left - inset, h = size.height - inset * 2
            func place(_ v: [Double]) -> [CGPoint] {
                v.enumerated().map { i, x in
                    CGPoint(x: left + w * (v.count == 1 ? 1 : CGFloat(i) / CGFloat(v.count - 1)),
                            y: inset + h * CGFloat(1 - (x - low) / range))
                }
            }
            if usual.count > 1 {
                context.stroke(linePath(place(usual)), with: .color(color.opacity(0.3)), style: GraphicsContext.line(1.5))
            }
            let line = place(values)
            if line.count > 1 {
                if fade {
                    context.fill(areaPath(line, bottom: size.height), with: .linearGradient(
                        Gradient(colors: [color.opacity(0.12), color.opacity(0)]),
                        startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                }
                context.stroke(linePath(line), with: .color(color), style: GraphicsContext.line())
            }
            if let last = line.last { context.endDot(at: last, color: dot) }
        }
    }
}

/// The three cardio-focus bars, each filled to its share (0…1).
public struct FitnessFocusBars: View {
    let shares: [Double]
    public init(shares: [Double]) { self.shares = shares }

    public var body: some View {
        VStack(spacing: FitnessStyle.cardGap) {
            ForEach(Array(shares.enumerated()), id: \.offset) { _, share in
                GeometryReader { geo in
                    let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
                    shape.fill(FitnessStyle.track)
                    if share > 0 {
                        shape.fill(LinearGradient(colors: [FitnessStyle.focusStart, FitnessStyle.focusEnd],
                                                  startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(geo.size.width * CGFloat(share), 8))
                    }
                }
                .frame(height: 8)
            }
        }
    }
}

// MARK: - The wheel

/// Six sectors of four rings, clockwise from the top, each filled from the centre out to its level.
public struct FitnessWheel: View {
    public struct Sector: Equatable {
        public let level: Int
        public let value: String
        public let name: String
        public init(level: Int, value: String, name: String) { self.level = level; self.value = value; self.name = name }
    }
    let sectors: [Sector]
    public init(sectors: [Sector]) { self.sectors = sectors }

    private static let rings = 4
    /// Where each sector's label sits from the wheel's centre, clockwise from the top.
    private static let labelOffsets: [CGSize] = [
        CGSize(width: 0, height: -106), CGSize(width: 111, height: -62), CGSize(width: 111, height: 62),
        CGSize(width: 0, height: 106), CGSize(width: -111, height: 62), CGSize(width: -111, height: -62),
    ]

    public var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outer = min(size.width, size.height) / 2
                let hole = outer * 0.15
                let step = (outer - hole) / CGFloat(Self.rings)
                let gap: CGFloat = 2
                // Each segment is drawn smaller by this much and then outlined by it, which rounds its corners.
                let round: CGFloat = 1.5
                for (i, sector) in sectors.enumerated() {
                    for ring in 0..<Self.rings {
                        let path = Self.segment(center: center, inner: hole + step * CGFloat(ring) + gap / 4 + round,
                                                outer: hole + step * CGFloat(ring + 1) - gap / 4 - round,
                                                middle: Double(i) * 60 - 90, gap: gap + round * 2)
                        let shading = Self.shading(level: sector.level, ring: ring, center: center, outer: outer)
                        context.fill(path, with: shading)
                        context.stroke(path, with: shading, style: StrokeStyle(lineWidth: round * 2, lineJoin: .round))
                    }
                }
            }
            .frame(width: FitnessStyle.wheelRadius * 2, height: FitnessStyle.wheelRadius * 2)
            .accessibilityHidden(true)
            ForEach(Array(sectors.prefix(Self.labelOffsets.count).enumerated()), id: \.offset) { i, sector in
                VStack(spacing: 0) {
                    Text(sector.value)
                        .font(StrandFont.number(15))
                        .foregroundStyle(FitnessStyle.levelColor(sector.level))
                    Text(sector.name)
                        .font(StrandFont.footnote.weight(.medium))
                        .foregroundStyle(FitnessStyle.textSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(width: 104)
                .offset(Self.labelOffsets[i])
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 262)
    }

    /// The outermost filled ring carries the full colour, those inside it a tint.
    private static func shading(level: Int, ring: Int, center: CGPoint, outer: CGFloat) -> GraphicsContext.Shading {
        guard ring < level else { return .color(FitnessStyle.track) }
        let isLast = ring == level - 1
        switch level {
        case 1: return .color(FitnessStyle.yellow)
        case 2: return .color(isLast ? FitnessStyle.one : FitnessStyle.greenTint)
        default:
            guard isLast else { return .color(FitnessStyle.tealTints[ring]) }
            return .radialGradient(Gradient(colors: [FitnessStyle.tealDeep, FitnessStyle.many]), center: center,
                                   startRadius: outer * 0.7, endRadius: outer)
        }
    }

    /// A 60-degree ring segment centred on `middle` degrees, with `gap` points kept clear between sectors.
    private static func segment(center: CGPoint, inner: CGFloat, outer: CGFloat, middle: Double, gap: CGFloat) -> Path {
        func half(_ r: CGFloat) -> Double { 30 - Double(gap / r) * 90 / .pi }
        return Path { path in
            path.addArc(center: center, radius: outer, startAngle: .degrees(middle - half(outer)),
                        endAngle: .degrees(middle + half(outer)), clockwise: false)
            path.addArc(center: center, radius: inner, startAngle: .degrees(middle + half(inner)),
                        endAngle: .degrees(middle - half(inner)), clockwise: true)
            path.closeSubpath()
        }
    }
}

// MARK: - Templates

/// A weight as split-flap digits with its unit.
public struct FitnessFlapNumber: View {
    let digits: String
    let unit: String
    public init(digits: String, unit: String) { self.digits = digits; self.unit = unit }

    public var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(digits.enumerated()), id: \.offset) { _, digit in
                let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
                Text(String(digit))
                    .font(StrandFont.number(16))
                    .foregroundStyle(FitnessStyle.textPrimary)
                    .frame(width: 24, height: 32)
                    .overlay { Rectangle().fill(FitnessStyle.card).frame(height: 1.5) }
                    .background(FitnessStyle.card, in: shape)
                    .overlay { shape.strokeBorder(FitnessStyle.border) }
            }
            Text(unit)
                .font(StrandFont.subhead)
                .foregroundStyle(FitnessStyle.textTertiary)
                .padding(.leading, NoopMetrics.space1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(digits + " " + unit)
    }
}
