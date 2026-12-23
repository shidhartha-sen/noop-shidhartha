import XCTest
@testable import StrandAnalytics

/// Expected values come from a plain numpy reading of the model file, which itself matches the trained
/// PyTorch model to within 3e-7. The Kotlin twin's tests carry the same literals.
final class ExerciseNetTests: XCTestCase {

    /// A two-layer model built from a formula, so the test needs no file: weights ((i*37 % 19) - 9) / 16.
    static func tinyModel(dropLastByte: Bool = false, extraByte: Bool = false) -> Data {
        let header = #"{"version":1,"window":16,"hop":8,"conv":[{"out":4,"in":6,"kernel":3},{"out":3,"in":4,"kernel":5}],"classes":[{"name":"A","catalogId":"a"},{"name":"B","catalogId":null},{"name":"Not exercise","catalogId":null}]}"#
        let count = 4 * 6 * 3 + 4 + 3 * 4 * 5 + 3 + 3 * 3 + 3
        var data = Data("NOOPXNET".utf8)
        let h = Data(header.utf8)
        withUnsafeBytes(of: UInt32(h.count).littleEndian) { data.append(contentsOf: $0) }
        data.append(h)
        for i in 0..<count {
            let value = Float(((i * 37) % 19) - 9) / 16
            withUnsafeBytes(of: value.bitPattern.littleEndian) { data.append(contentsOf: $0) }
        }
        if dropLastByte { data.removeLast() }
        if extraByte { data.append(0) }
        return data
    }

    static func rows(_ n: Int) -> [[Double]] {
        (0..<n).map { t in (0..<6).map { c in Double(((t * 7 + c * 3) % 11) - 5) / 8.0 } }
    }

    /// One second of raw columns, different every second.
    static func columns(second: Int64) -> [Int16] {
        (0..<600).map { Int16((($0 * 131 + Int(second) * 59) % 2001) - 1000) }
    }

    /// A tracker fed `seconds` seconds from second 100, with a set started before the first.
    static func track(_ net: ExerciseNet, seconds: Int64) -> ExerciseNet.Tracker {
        var tracker = ExerciseNet.Tracker(net: net)
        tracker.startSet(atMs: 100_000)
        for second in 100..<100 + seconds { tracker.add(baseTs: second, columns: columns(second: second)) }
        return tracker
    }

    func testTinyModelLogitsMatchTheOracle() throws {
        let net = try XCTUnwrap(ExerciseNet.load(Self.tinyModel()))
        XCTAssertEqual(net.labels.map(\.name), ["A", "B", "Not exercise"])
        XCTAssertEqual(net.labels.map(\.catalogId), ["a", nil, nil])
        XCTAssertEqual(net.window, 16)
        XCTAssertEqual(net.hop, 8)
        let z = try XCTUnwrap(net.logits(Self.rows(16)))
        XCTAssertEqual(z, [0.02547454833984375, -0.3658599853515625, -0.7571945190429688])
    }

    func testTrackerAveragesEveryWindowOfTheSet() throws {
        let net = try XCTUnwrap(ExerciseNet.load(Self.tinyModel()))
        var tracker = Self.track(net, seconds: 2)
        let g = try XCTUnwrap(tracker.guess)
        XCTAssertEqual(g.windows, 11)
        XCTAssertEqual(g.classIndex, 0)
        XCTAssertEqual(g.probability, 0.43745267127435794, accuracy: 1e-12)
        XCTAssertNil(g.suggestedId)   // below suggestProbability
        tracker.endSet()
        tracker.add(baseTs: 102, columns: Self.columns(second: 102))
        XCTAssertEqual(tracker.guess?.windows, 11)
    }

    /// A set starting mid-way takes in the kept rows from its start, not the whole history.
    func testTrackerSeedsTheSetFromItsStart() throws {
        let net = try XCTUnwrap(ExerciseNet.load(Self.tinyModel()))
        var tracker = ExerciseNet.Tracker(net: net)
        tracker.add(baseTs: 100, columns: Self.columns(second: 100))
        tracker.add(baseTs: 101, columns: Self.columns(second: 101))
        XCTAssertNil(tracker.guess)
        tracker.startSet(atMs: 101_600)   // the last 20 rows: one window
        XCTAssertEqual(tracker.guess?.windows, 1)
        XCTAssertEqual(tracker.guess?.classIndex, 0)
        tracker.startSet(atMs: 101_700)   // 15 rows: not a window yet
        XCTAssertNil(tracker.guess)
        tracker.add(baseTs: 102, columns: Array(repeating: 0, count: 599))
        XCTAssertNil(tracker.guess)
    }

    func testSuggestedIdNeedsACatalogIdAndEnoughProbability() {
        let a = ExerciseNet.Label(name: "A", catalogId: "a")
        let rest = ExerciseNet.Label(name: "Not exercise", catalogId: nil)
        XCTAssertEqual(ExerciseNet.Guess(classIndex: 0, label: a, probability: 0.5, windows: 1).suggestedId, "a")
        XCTAssertNil(ExerciseNet.Guess(classIndex: 0, label: a, probability: 0.49, windows: 1).suggestedId)
        XCTAssertNil(ExerciseNet.Guess(classIndex: 2, label: rest, probability: 0.99, windows: 1).suggestedId)
    }

    func testWrongShapeGivesNothing() throws {
        let net = try XCTUnwrap(ExerciseNet.load(Self.tinyModel()))
        XCTAssertNil(net.logits(Self.rows(15)))
        XCTAssertNil(net.logits(Self.rows(17)))
        XCTAssertNil(net.logits(Array(repeating: [0, 0, 0], count: 16)))
    }

    func testMalformedFilesAreRefused() {
        XCTAssertNil(ExerciseNet.load(Data()))
        XCTAssertNil(ExerciseNet.load(Data("NOTAMODEL123".utf8)))
        XCTAssertNil(ExerciseNet.load(Self.tinyModel(dropLastByte: true)))
        XCTAssertNil(ExerciseNet.load(Self.tinyModel(extraByte: true)))
    }

    func testSamplesHalveTheRateAndScale() {
        let columns = (0..<600).map { Int16((($0 * 131) % 2001) - 1000) }
        let rows = ExerciseNet.samples(columns: columns)
        XCTAssertEqual(rows.count, 50)
        XCTAssertEqual(rows[0], [-0.2281494140625, 0.0389404296875, -0.1824951171875,
                                 0.21148681640625, -0.34210205078125, 0.32562255859375])
        XCTAssertEqual(rows[49], [-0.0250244140625, -0.002197265625, 0.0206298828125,
                                  -0.50201416015625, 0.16571044921875, -0.38787841796875])
        XCTAssertTrue(ExerciseNet.samples(columns: Array(columns.dropLast())).isEmpty)
    }

    /// The model file the apps ship parses, and gives the oracle's answer on a fixed input.
    func testShippedModelLoadsAndAgreesWithTheOracle() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Strand/Resources/ExerciseNet.bin")
        let net = try XCTUnwrap(ExerciseNet.load(try Data(contentsOf: url)))
        XCTAssertEqual(net.labels.count, 38)
        XCTAssertEqual(net.window, 250)
        XCTAssertEqual(net.hop, 125)
        XCTAssertEqual(net.labels.filter { $0.catalogId != nil }.count, 29)
        XCTAssertTrue(net.labels.contains { $0.name == ExerciseNet.restLabel && $0.catalogId == nil })
        let g = try XCTUnwrap(Self.track(net, seconds: 8).guess)
        XCTAssertEqual(g.windows, 2)
        XCTAssertEqual(g.classIndex, 28)
        XCTAssertEqual(g.label.name, "Side plank")
        XCTAssertEqual(g.probability, 0.8997304718553049, accuracy: 1e-9)
        XCTAssertNil(g.suggestedId)   // no catalog entry for it
    }
}
