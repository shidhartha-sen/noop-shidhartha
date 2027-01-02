import XCTest
import WhoopStore
@testable import StrandAnalytics

/// The Swift half of the `FitnessOverview` parity pair. `render` walks the same cases as the Kotlin
/// `FitnessOverviewTest`, and both sides pin the same literal, so a drift in either one fails.
final class FitnessOverviewTests: XCTestCase {
    private typealias F = FitnessOverview

    private func num(_ v: Double) -> String { String(format: "%.6f", v) }
    private func list(_ v: [Int]) -> String { v.map(String.init).joined(separator: " ") }

    private func render() -> [String] {
        var out: [String] = []
        let counts = ["2026-12-01": 1, "2027-01-01": 2, "2027-01-02": 4, "2024-02-29": 1, "2024-03-31": 3]
        for (today, first) in [("2027-01-02", 0), ("2024-03-15", 1), ("2026-03-01", 6), ("nope", 0)] {
            for m in F.months(today: today, counts: counts, firstWeekday: first) {
                let marks = m.cells.map { c -> String in
                    let mark: String
                    switch c.mark {
                    case .outside: mark = "_"
                    case .rest: mark = "0"
                    case .one: mark = "1"
                    case .two: mark = "2"
                    case .many: mark = "3"
                    case .future: mark = "."
                    }
                    return c.isToday ? "[\(mark)]" : mark
                }.joined()
                out.append("\(today)/\(first) \(m.year)-\(m.month) \(marks)")
            }
        }

        let acts = [("2027-01-02", 1800), ("2026-12-04", 600), ("2026-12-03", 900), ("2026-11-04", 50),
                    ("2026-11-03", 7777), ("2026-12-20", 1200), ("2026-12-20", 300), ("2026-12-25", -60),
                    ("2027-01-03", 999), ("bad", 5)]
            .map { FitnessDayStrip.Activity(dayKey: $0.0, durationS: $0.1, strain: nil, energyKcal: nil) }
        for set in [acts, [acts[0]], []] {
            let s = F.activitySummary(set, today: "2027-01-02")!
            out.append("\(s.startKey) \(s.totalS) \(s.changeS.map(String.init) ?? "nil") | \(list(s.cumulativeS)) | \(list(s.previousCumulativeS)) | \(list(s.activeDays))")
        }

        func day(_ d: String, _ s: Double, _ lo: Double, _ hi: Double) -> F.StrainDay {
            F.StrainDay(day: d, strain: s, targetLow: lo, targetHigh: hi)
        }
        let base = [day("2026-12-31", 9, 10, 14), day("2026-12-04", 16, 14, 18), day("2026-12-03", 1, 4, 10),
                    day("2026-12-10", 3, 10, 10)]
        for extra in [[], [day("2027-01-02", 5, 10, 14)], [day("2027-01-02", 18.4, 10, 14)],
                      [day("2027-01-02", 12, 10, 14)]] {
            let p = F.strainPerformance(base + extra, today: "2027-01-02")!
            out.append("strain \(p.latest) \(p.percent) " + p.points.map { "\($0.index):\(num($0.position))" }.joined(separator: " "))
        }

        for (a, c) in [(11.1, 10.0), (11.0, 10.0), (8.9, 10.0), (9.5, 10.0), (5.0, 0.0)] {
            out.append("load \(a)/\(c) \(F.loadAgainstUsual(acute: a, chronic: c).map { "\($0)" } ?? "nil")")
        }
        for z in [[10.0, 20, 30, 5, 2.5], [0, 0, 0, 0, 0], [1, 1, 1, 1, 2], [5, 5, 5, 5], [-4, 0, 0, 0, 3]] {
            out.append("focus " + F.cardioFocus(zoneMinutes: z).map { "\($0.focus):\(num($0.share)):\($0.percent)" }.joined(separator: " "))
        }
        for b in [[], [30], [30, 34], [30, 33], [30, 32, 20]] {
            out.append("hrr \(list(b)) \(F.recoveryAgainstUsual(b).map { "\($0)" } ?? "nil")")
        }

        func lift(_ id: String, _ ts: Int, _ ex: String, _ w: Double?, _ r: Int?, _ p: LiftMuscle?,
                  _ s: [LiftMuscle] = [], warm: Bool = false) -> F.StrengthSet {
            F.StrengthSet(sessionId: id, sessionTs: ts, exercise: ex, isWarmup: warm, weightKg: w, reps: r, primary: p, secondary: s)
        }
        let sets = [
            lift("a", 100, "Bench Press", 60, 10, .chest, [.triceps, .frontDelts, .biceps]),
            lift("a", 100, "Bench Press", 40, 10, .chest, [.triceps], warm: true),
            lift("a", 100, "Bench Press", 62.5, 8, .chest, [.triceps]),
            lift("b", 300, "Bench Press", 65, 8, .chest, [.triceps]),
            lift("c", 200, "Bench Press", 65, 0, .chest),
            lift("c", 200, "Bench Press", 61.25, 9, .chest),
            lift("a", 100, "Plank", nil, 1, .abs), lift("b", 300, "Plank", nil, nil, .abs),
            lift("a", 100, "Pullups", nil, 8, .lats, [.biceps]), lift("b", 300, "Pullups", nil, 10, .lats, [.biceps, .upperBack]),
            lift("b", 300, "Squat", 100, 5, .quads, [.glutes, .lowerBack]), lift("c", 200, "Squat", 102.5, 5, .quads),
            lift("c", 200, "Neck curl", 10, 10, .neck, [.traps]), lift("c", 200, "Mystery", 10, 10, nil, [.calves]),
        ]
        let stats = F.regionStats(sets)
        out.append("regions " + stats.map { "\($0.region):\(num($0.volumeKg)):\($0.sessions):\(num($0.sets))" }.joined(separator: " "))
        out.append("levels " + list(F.ringLevels(stats.map(\.volumeKg))) + " / " + list(F.ringLevels([0, 25, 25.01, 75, 100])) + " / " + list(F.ringLevels([0, 0])))
        for p in F.progression(sets, limit: 9) {
            out.append("prog \(p.exercise) \(p.sessions) " + p.values.map(num).joined(separator: " "))
        }

        for items in [[F.TemplateItem(sets: 3, reps: 8, weightKg: 60), F.TemplateItem(sets: nil, reps: 10, weightKg: nil)],
                      [F.TemplateItem(sets: 0, reps: nil, weightKg: 20)], []] {
            let t = F.templateSummary(items)
            out.append("template \(t.exercises) \(t.sets) \(t.volumeKg.map(num) ?? "nil")")
        }
        for (ids, pins) in [(["a", "b", "c", "d"], []), (["a", "b", "c", "d", "e"], []), (["a", "b", "c"], ["c", "x", "a"]), ([], ["a"])] as [([String], [String])] {
            out.append("visible " + F.visibleTemplates(ids, pinned: pins).joined(separator: ","))
        }
        return out
    }

    func testMatchesThePinnedOutput() {
        let lines = render()
        XCTAssertEqual(lines, Self.expected, "\n" + lines.joined(separator: "\n"))
    }

    func testEveryMuscleButTheNeckHasARegion() {
        XCTAssertEqual(LiftMuscle.allCases.filter { FitnessOverview.region(of: $0) == nil }, [.neck])
    }

    private static let expected: [String] = [
        "2027-01-02/0 2026-12 __1000000000000000000000000000000__",
        "2027-01-02/0 2027-1 _____2[3].............................______",
        "2024-03-15/1 2024-2 ___00000000000000000000000000001___",
        "2024-03-15/1 2024-3 ____00000000000000[0]................",
        "2026-03-01/6 2026-2 _0000000000000000000000000000______",
        "2026-03-01/6 2026-3 _[0]..............................___",
        "2026-12-04 3900 2950 | 600 600 600 600 600 600 600 600 600 600 600 600 600 600 600 600 2100 2100 2100 2100 2100 2100 2100 2100 2100 2100 2100 2100 2100 3900 | 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 50 950 | 0 16 21 29",
        "2026-12-04 1800 nil | 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 1800 |  | 29",
        "2026-12-04 0 nil | 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 |  | ",
        "strain below 10 0:0.500000 27:-0.250000",
        "strain below 10 0:0.500000 27:-0.250000",
        "strain above 31 0:0.500000 27:-0.250000 29:2.100000",
        "strain within 0 0:0.500000 27:-0.250000 29:0.500000",
        "load 11.1/10.0 above",
        "load 11.0/10.0 within",
        "load 8.9/10.0 below",
        "load 9.5/10.0 within",
        "load 5.0/0.0 nil",
        "focus highAerobic:0.518519:52 lowAerobic:0.444444:44 anaerobic:0.037037:4",
        "focus ",
        "focus lowAerobic:0.333333:33 highAerobic:0.333333:33 anaerobic:0.333333:33",
        "focus ",
        "focus anaerobic:1.000000:100 lowAerobic:0.000000:0 highAerobic:0.000000:0",
        "hrr  nil",
        "hrr 30 nil",
        "hrr 30 34 above",
        "hrr 30 33 within",
        "hrr 30 32 20 below",
        "regions chest:2171.250000:3:4.000000 back:0.000000:2:3.000000 legs:1012.500000:2:2.500000 shoulders:0.000000:0:0.500000 core:0.000000:2:2.000000 arms:0.000000:0:2.500000",
        "levels 4 0 2 0 0 0 / 0 1 2 3 4 / 0 0",
        "prog Bench Press 3 80.000000 79.625000 82.333333",
        "prog Pullups 2 8.000000 10.000000",
        "prog Squat 2 119.583333 116.666667",
        "template 2 4 1440.000000",
        "template 1 1 nil",
        "template 0 0 nil",
        "visible a,b,c,d",
        "visible a,b,c",
        "visible c,a",
        "visible ",
    ]
}
