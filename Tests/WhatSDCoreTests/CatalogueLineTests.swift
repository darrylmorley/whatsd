import XCTest
@testable import WhatSDCore

final class CatalogueLineTests: XCTestCase {
    private let fingerprint = CardModelFingerprint(mid: 2, oid: "TM", pnm: "SD16G", prv: "3.0")
    private var card: SDCard {
        SDCard(productName: "SD16G", manufacturerID: 2, oemID: "TM", productRevision: "3.0", connection: .builtIn)
    }

    private func catalogue(_ writes: [Double?], fakes: Int = 0) -> CardCatalogue {
        let rows = writes.enumerated().map { index, write in
            CardReportRow(issue: index + 1, status: .accepted, fingerprint: fingerprint, reader: .builtIn,
                          speed: write.map { .init(writeMBps: $0, readMBps: $0, sampleBytes: 1 << 30) },
                          capacityTest: index < fakes ? .fake : .none)
        }
        return CardCatalogue.build(from: CardReportsFile(updated: "2026-12-02", reports: rows))
    }

    func testNoIdentity() {
        var c = card; c.oemID = nil
        XCTAssertEqual(catalogue([20]).line(for: c), CatalogueLine(
            text: "This card doesn\u{2019}t report a full identity, so it can\u{2019}t be matched to the catalogue.",
            tone: .neutral, canReport: false, model: nil))
    }

    func testNotInTheCatalogue() {
        XCTAssertEqual(catalogue([]).line(for: card), CatalogueLine(
            text: "Not in the catalogue yet.", tone: .neutral, canReport: true, model: nil))
    }

    func testOneTwoAndThreeReports() {
        XCTAssertEqual(catalogue([21.4]).line(for: card).text, "In the catalogue: 1 report, write 21 MB/s.")
        XCTAssertEqual(catalogue([19, 23]).line(for: card).text, "In the catalogue: 2 reports, write 19 and 23 MB/s.")
        XCTAssertEqual(catalogue([19, 21, 30]).line(for: card).text,
                       "In the catalogue: typical write 21 MB/s (3 reports).")
        XCTAssertEqual(catalogue([nil, nil]).line(for: card).text, "In the catalogue: 2 reports, no speed results yet.")
        let line = catalogue([20]).line(for: card)
        XCTAssertEqual(line.tone, .info)
        XCTAssertEqual(line.model, fingerprint)
        XCTAssertTrue(line.canReport)
    }

    func testFakeReportsAreAWarningWithTheRatio() {
        let line = catalogue([19, 21, 30, nil], fakes: 1).line(for: card)
        XCTAssertEqual(line.tone, .warning)
        XCTAssertEqual(line.text, "In the catalogue: typical write 21 MB/s (4 reports). 1 of 4 reports found fake capacity.")
    }
}
