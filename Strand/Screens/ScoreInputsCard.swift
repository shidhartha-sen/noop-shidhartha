import SwiftUI
import StrandDesign

/// Today's value of each input to a score, compared with the 30 days before it. Pure, so the comparison
/// can be tested without a view. Twin of Android `ScoreInputCompare`.
enum ScoreInputCompare {
    static let windowDays = 30

    private static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// The day key `n` calendar days before `day` ("yyyy-MM-dd"), or nil for an unparseable key.
    static func day(_ day: String, minus n: Int) -> String? {
        guard let d = dayParser.date(from: day) else { return nil }
        return dayParser.string(from: d.addingTimeInterval(-Double(n) * 86_400))
    }

    /// Mean of the values on the `windowDays` days BEFORE `day` (the day itself excluded). nil when none of
    /// those days has a value.
    static func priorMean(_ byDay: [String: Double], day: String) -> Double? {
        var sum = 0.0
        var count = 0
        for n in 1...windowDays {
            if let key = Self.day(day, minus: n), let v = byDay[key] {
                sum += v
                count += 1
            }
        }
        return count == 0 ? nil : sum / Double(count)
    }

    /// 1 when today is above the 30-day mean, -1 when below, 0 when there is nothing to compare or the two
    /// are within 1% of each other (too close for an arrow to mean anything).
    static func direction(today: Double?, mean: Double?) -> Int {
        guard let today, let mean else { return 0 }
        let tolerance = Swift.max(abs(mean) * 0.01, 1e-9)
        if today > mean + tolerance { return 1 }
        if today < mean - tolerance { return -1 }
        return 0
    }
}

/// Which workout sports count toward "Strength activity time": the strength names the workout catalog,
/// the activity-file importer and Apple Health / Health Connect use. Case-insensitive. Twin of Android
/// `StrengthSports`.
enum StrengthSports {
    static let names: Set<String> = [
        "strength", "strength training", "weightlifting", "bodybuilding",
        "functional strength training", "traditional strength training",
    ]

    static func isStrength(_ sport: String) -> Bool {
        names.contains(sport.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
    }
}

/// One row of a score's inputs card.
struct ScoreInputRow: Identifiable {
    let id: String
    let icon: String
    let title: String
    /// Today's value as the row prints it ("—" when today has none).
    let valueText: String
    /// `ScoreInputCompare.direction` against the 30 days before.
    let direction: Int
}

/// The inputs card under the Charge and Effort heroes: one divided row per input (icon, name, today's
/// value with an up or down marker against the last 30 days), and a footer that says what the markers
/// compare. Flat, design tokens only. Twin of Android `ScoreInputsCard`.
struct ScoreInputsCard: View {
    let rows: [ScoreInputRow]

    var body: some View {
        NoopCard {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                    if idx > 0 { Divider().overlay(StrandPalette.hairline) }
                    rowView(row)
                }
                footer.padding(.top, NoopMetrics.space3)
            }
        }
    }

    private func rowView(_ row: ScoreInputRow) -> some View {
        HStack(spacing: NoopMetrics.space3) {
            Image(systemName: row.icon)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(StrandPalette.textSecondary)
                .frame(width: 28)
            Text(row.title.uppercased())
                .font(StrandFont.subhead.weight(.bold))
                .tracking(1.2)
                .foregroundStyle(StrandPalette.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: NoopMetrics.space2)
            if row.direction != 0 { marker(up: row.direction > 0) }
            Text(row.valueText)
                .font(StrandFont.number(20, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(StrandPalette.textPrimary)
        }
        .padding(.vertical, 18)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [row.title, row.valueText].joined(separator: ", ")))
    }

    private func marker(up: Bool) -> some View {
        Image(systemName: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(up ? StrandPalette.statusPositive : StrandPalette.statusWarning)
    }

    private var footer: some View {
        HStack(spacing: NoopMetrics.space3) {
            HStack(spacing: 3) {
                marker(up: true)
                marker(up: false)
            }
            (Text("Today").foregroundColor(StrandPalette.textPrimary)
                + Text(" ")
                + Text("vs. last 30 days").foregroundColor(StrandPalette.textTertiary))
                .font(StrandFont.subhead)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoopMetrics.space3)
        .padding(.vertical, NoopMetrics.space3)
        .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: NoopMetrics.pillRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
