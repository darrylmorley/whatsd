import XCTest
@testable import WhatSDCore

final class CardCatalogueTests: XCTestCase {
    private let toshiba = CardModelFingerprint(mid: 2, oid: "TM", pnm: "SD16G", prv: "3.0")
    private let fake = CardModelFingerprint(mid: 0x22, oid: "#E", pnm: "#EStora", prv: "1.0")

    private func row(
        _ issue: Int?, _ fingerprint: CardModelFingerprint? = nil, status: CardReportRow.Status = .accepted,
        brand: String? = "Toshiba", reader: CardReaderKind = .builtIn, write: Double? = nil,
        sample: Int64 = 1 << 30, capacity: CardReportRow.CapacityTest = .none,
        verdict: CardReportRow.Verdict? = nil, size: Int64 = 16_000_000_000, printed: String? = "Class 10"
    ) -> CardReportRow {
        CardReportRow(
            issue: issue, status: status, fingerprint: fingerprint ?? toshiba, brand: brand,
            model: "Exceria", advertisedBytes: size, printedClass: printed, reader: reader,
            speed: write.map { .init(writeMBps: $0, readMBps: $0 + 2, sampleBytes: sample) },
            capacityTest: capacity, verdict: verdict)
    }

    private func catalogue(_ rows: [CardReportRow]) -> CardCatalogue {
        CardCatalogue.build(from: CardReportsFile(updated: "2026-12-02", reports: rows))
    }

    // MARK: - Fingerprint

    private var card: SDCard {
        SDCard(productName: "SD16G", manufacturerID: 2, oemID: "TM", serialNumber: "0x9a3c51e7",
               productRevision: "3.0", connection: .builtIn)
    }

    func testFingerprintFromAFullCard() {
        XCTAssertEqual(CardModelFingerprint(card: card), toshiba)
    }

    func testAnyMissingOrBlankFieldGivesNoFingerprint() {
        var c = card; c.manufacturerID = nil
        XCTAssertNil(CardModelFingerprint(card: c))
        c = card; c.oemID = nil; c.applicationID = 0x0102     // OID didn't decode
        XCTAssertNil(CardModelFingerprint(card: c))
        c = card; c.productName = "  "
        XCTAssertNil(CardModelFingerprint(card: c))
        c = card; c.productRevision = ""
        XCTAssertNil(CardModelFingerprint(card: c))
    }

    func testControlCharactersAreDroppedSoReportAndLookupAgree() {
        var c = card; c.productName = "SD\u{0}16\tG"
        XCTAssertEqual(CardModelFingerprint(card: c)?.pnm, "SD16G")
        let fields = CardReportFields(card: c, appVersion: nil, speed: nil, capacityTest: .none)!
        XCTAssertEqual(CardReportFields.parse(table: fields.table)?.fingerprint, CardModelFingerprint(card: c))
    }

    func testFingerprintFieldsAreTrimmed() {
        var c = card; c.productName = " SD16G "
        XCTAssertEqual(CardModelFingerprint(card: c), toshiba)
    }

    // MARK: - Aggregation

    func testOnlyAcceptedRowsWithAnIssueCount() {
        let cat = catalogue([row(1), row(2, status: .needsReview), row(nil)])
        XCTAssertEqual(cat.models.count, 1)
        XCTAssertEqual(cat.models.first?.reportCount, 1)
        XCTAssertEqual(cat.models.first?.issues, [1])
    }

    func testDuplicateIssueNumbersCountOnce() {
        XCTAssertEqual(catalogue([row(1, write: 20), row(1, write: 30)]).models.first?.reportCount, 1)
    }

    func testOnlyBuiltInSpeedsWithABigEnoughSampleCount() {
        let m = catalogue([
            row(1, write: 20), row(2, reader: .usb, write: 40), row(3, reader: .unknown, write: 50),
            row(4, write: 90, sample: 64 << 20), row(5),
        ]).models.first!
        XCTAssertEqual(m.write.values, [20])
        XCTAssertEqual(m.read.values, [22])
        XCTAssertEqual(m.reportCount, 5)
    }

    func testTypicalNeedsThreeReportsAndIsTheMedian() {
        XCTAssertNil(SpeedFigure(values: [20]).typical)
        XCTAssertNil(SpeedFigure(values: [20, 30]).typical)
        XCTAssertEqual(SpeedFigure(values: [30, 10, 20]).typical, 20)
        XCTAssertEqual(SpeedFigure(values: [10, 20, 30, 100]).typical, 25)
    }

    func testVerdictRules() {
        func verdict(_ rows: [CardReportRow]) -> CatalogueModel.Verdict? { catalogue(rows).models.first?.verdict }
        XCTAssertEqual(verdict([row(1, verdict: .genuine)]), .unrated)              // one report: no badge
        XCTAssertEqual(verdict([row(1, verdict: .genuine), row(2, verdict: .genuine)]), .genuine)
        XCTAssertEqual(verdict([row(1, verdict: .genuine), row(2, verdict: .suspect)]), .suspect)
        XCTAssertEqual(verdict([row(1, verdict: .confirmedFake)]), .confirmedFake)
        XCTAssertEqual(verdict([row(1, verdict: .confirmedFake), row(2, verdict: .suspect)]), .confirmedFake)
        XCTAssertEqual(verdict([row(1, verdict: .confirmedFake), row(2, verdict: .genuine)]), .mixed)
        XCTAssertEqual(verdict([row(1), row(2)]), .unrated)                         // no verdicts
        // Fake-capacity tests count even without the developer's verdict.
        XCTAssertEqual(verdict([row(1, capacity: .fake), row(2)]), .suspect)
        XCTAssertEqual(verdict([row(1, capacity: .fake), row(2, verdict: .genuine), row(3, verdict: .genuine)]), .mixed)
    }

    func testFakeReportsCountCapacityFakesAndConfirmedFakes() {
        let m = catalogue([
            row(1, capacity: .fake), row(2, verdict: .confirmedFake), row(3, capacity: .fake, verdict: .confirmedFake),
            row(4, capacity: .genuine), row(5),
        ]).models.first!
        XCTAssertEqual(m.fakeReports, 3)
    }

    func testSameFingerprintUnderTwoBrandsUsesTheMostCommon() {
        let m = catalogue([row(1, brand: "Toshiba"), row(2, brand: "Kioxia"), row(3, brand: "Kioxia")]).models.first!
        XCTAssertEqual(m.brand, "Kioxia")
        // A tie goes to the earliest report.
        XCTAssertEqual(catalogue([row(1, brand: "Toshiba"), row(2, brand: "Kioxia")]).models.first?.brand, "Toshiba")
    }

    func testSizesClassesAndManufacturer() {
        let m = catalogue([row(1, size: 32_000_000_000), row(2, size: 16_000_000_000), row(3, printed: nil)]).models.first!
        XCTAssertEqual(m.advertisedSizes, [16_000_000_000, 32_000_000_000])
        XCTAssertEqual(m.printedClasses, ["Class 10"])
        XCTAssertEqual(m.manufacturer, "Toshiba / Kioxia")
    }

    func testModelsAreSortedByReportCount() {
        let cat = catalogue([row(1, fake), row(2), row(3)])
        XCTAssertEqual(cat.models.map(\.fingerprint), [toshiba, fake])
        XCTAssertEqual(cat.updated, "2026-12-02")
    }

    // MARK: - Matching and search

    func testMatchesACardByFingerprint() {
        let cat = catalogue([row(1), row(2, fake)])
        XCTAssertEqual(cat.model(for: card)?.fingerprint, toshiba)
        var other = card; other.productRevision = "4.0"
        XCTAssertNil(cat.model(for: other))
        var blank = card; blank.oemID = nil
        XCTAssertNil(cat.model(for: blank))
    }

    func testSearch() {
        let cat = catalogue([row(1), row(2, fake, brand: "Unbranded")])
        XCTAssertEqual(cat.search("").count, 2)
        XCTAssertEqual(cat.search("  ").count, 2)
        XCTAssertEqual(cat.search("toshiba").map(\.fingerprint), [toshiba])   // brand and manufacturer
        XCTAssertEqual(cat.search("EXCERIA").count, 2)                         // model
        XCTAssertEqual(cat.search("estora").map(\.fingerprint), [fake])        // product name
        XCTAssertEqual(cat.search("kioxia").map(\.fingerprint), [toshiba])     // manufacturer name
        XCTAssertEqual(cat.search("nothing").count, 0)
    }

    // MARK: - File

    func testTheEmbeddedDataIsBase64OfTheDataFile() throws {
        // Base64 can't carry Swift syntax (for example a `\#(...)` interpolation
        // in a reported product name), so issue text can never become code.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("data/card-reports.json"))
        XCTAssertEqual(Data(base64Encoded: CardReportsData.base64), data)
        let source = try String(contentsOf: root.appendingPathComponent("Sources/WhatSDCore/CardReportsData.swift"),
                                encoding: .utf8)
        XCTAssertFalse(source.contains("\\"))
        XCTAssertFalse(source.contains("#\""))
    }

    func testTheEmbeddedDataDecodes() throws {
        let file = try CardCatalogue.decodeEmbedded()
        XCTAssertEqual(file.version, 1)
        XCTAssertFalse(file.updated.isEmpty)
        XCTAssertEqual(CardCatalogue.shared.updated, file.updated)
    }

    func testABrokenFileGivesAnEmptyCatalogueNotACrash() {
        XCTAssertEqual(CardCatalogue.load(json: "{ not json").models, [])
        XCTAssertEqual(CardCatalogue.load(json: #"{"version": 2, "updated": "x", "reports": []}"#).models, [])
    }

    func testTheFileRoundTripsThroughJSON() throws {
        let file = CardReportsFile(updated: "2026-12-02", reports: [row(1, write: 20, verdict: .confirmedFake)])
        let data = try JSONEncoder().encode(file)
        XCTAssertEqual(try JSONDecoder().decode(CardReportsFile.self, from: data), file)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("\"needs-review\"") == false)
        let review = try JSONEncoder().encode(row(2, status: .needsReview))
        XCTAssertTrue(String(decoding: review, as: UTF8.self).contains("needs-review"))
    }
}

final class CatalogueGradesTests: XCTestCase {
    private let fp = CardModelFingerprint(mid: 2, oid: "TM", pnm: "SD16G", prv: "3.0")

    private func row(_ issue: Int, _ printed: String?, status: CardReportRow.Status = .accepted) -> CardReportRow {
        CardReportRow(issue: issue, status: status, fingerprint: fp, printedClass: printed, reader: .builtIn)
    }

    private func grades(_ rows: [CardReportRow]) -> CatalogueGrades? {
        CardCatalogue.build(from: CardReportsFile(updated: "x", reports: rows)).models.first?.grades
    }

    func testMajorityPerFamily() {
        let result = grades([
            row(1, "Class 10 U1 V10"), row(2, "Class 10 U1 V10"), row(3, "U3 V30 A1"),
        ])
        XCTAssertEqual(result?.grades, PrintedGrades(uhs: .u1, video: .v10, app: .a1))
        XCTAssertEqual(result?.reportCount, 3)
    }

    func testTieDropsTheFamily() {
        let result = grades([row(1, "U1 V10"), row(2, "U3 V10")])
        XCTAssertEqual(result?.grades, PrintedGrades(uhs: nil, video: .v10, app: nil))
    }

    func testCountOnlyReportsWithAGrade() {
        let result = grades([row(1, "Class 10"), row(2, nil), row(3, "U1"), row(4, "junk")])
        XCTAssertEqual(result?.reportCount, 1)
        XCTAssertEqual(result?.grades, PrintedGrades(uhs: .u1))
    }

    func testNoGradesGivesNil() {
        XCTAssertNil(grades([row(1, "Class 10"), row(2, nil)]))
    }

    func testRejectedReportsIgnored() {
        let result = grades([row(1, "U1"), row(2, "U3", status: .needsReview), row(3, "U1")])
        XCTAssertEqual(result?.grades.uhs, .u1)
        XCTAssertEqual(result?.reportCount, 2)
    }
}
