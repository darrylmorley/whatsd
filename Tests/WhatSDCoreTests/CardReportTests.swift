import XCTest
@testable import WhatSDCore

final class CardReportTests: XCTestCase {
    private let serial = "0x9a3c51e7"

    private var card: SDCard {
        SDCard(
            productName: "SD16G", manufacturerID: 2, oemID: "TM", serialNumber: serial,
            manufactureDate: "2023-11", productRevision: "3.0", capacityInBytes: 15_931_539_456,
            printedSpeedClass: "Class 10", bsdName: "disk4", connection: .builtIn,
            reader: SDCardReader(name: "Jane's MacBook Pro reader"),
            volumes: [SDCardVolume(name: "Jane's Photos", mountPoint: "/Volumes/Jane's Photos")]
        )
    }

    private let speed = CardReportRow.Speed(writeMBps: 21.4, readMBps: 23.9, sampleBytes: 1 << 30)

    private var fields: CardReportFields {
        CardReportFields(card: card, appVersion: "1.0.0", speed: speed, capacityTest: .genuine)!
    }

    private func decodedQuery(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
    }

    // MARK: - Fields

    func testFieldsFromACard() {
        XCTAssertEqual(fields, CardReportFields(
            fingerprint: CardModelFingerprint(mid: 2, oid: "TM", pnm: "SD16G", prv: "3.0"),
            manufacturer: "Toshiba / Kioxia", advertisedBytes: 15_931_539_456, printedClass: "Class 10",
            reader: .builtIn, appVersion: "1.0.0", speed: speed, capacityTest: .genuine))
    }

    func testNoFingerprintNoReport() {
        var c = card; c.oemID = nil
        XCTAssertNil(CardReportFields(card: c, appVersion: nil, speed: nil, capacityTest: .none))
    }

    // MARK: - Privacy

    func testNothingPersonalReachesTheURL() {
        let url = CardReportLink.url(for: fields).url.absoluteString
        let decoded = decodedQuery(CardReportLink.url(for: fields).url).values.joined(separator: "\n")
        for secret in [serial, "9a3c51e7", "disk4", "Jane", "Volumes", "2023-11"] {
            XCTAssertFalse(url.contains(secret), secret)
            XCTAssertFalse(decoded.contains(secret), secret)
        }
    }

    func testASerialHiddenInsideTheProductNameIsStillOnlyTheProductName() {
        // The table shows pnm as reported; the serial field itself never appears.
        var c = card; c.productName = "9a3c5"
        let f = CardReportFields(card: c, appVersion: nil, speed: nil, capacityTest: .none)!
        XCTAssertFalse(f.table.contains(serial))
    }

    // MARK: - Table

    func testTableRoundTrips() {
        XCTAssertEqual(CardReportFields.parse(table: fields.table), fields)
        let minimal = CardReportFields(fingerprint: CardModelFingerprint(mid: 0x22, oid: "#E", pnm: "#EStora", prv: "1.0"),
                                       reader: .usb)
        XCTAssertEqual(CardReportFields.parse(table: minimal.table), minimal)
    }

    func testAwkwardCharactersAreSanitisedAndRoundTrip() {
        let tricky = CardReportFields(fingerprint: CardModelFingerprint(mid: 1, oid: "A|", pnm: "x`|\\y", prv: "1\n2"),
                                      reader: .builtIn)
        let table = tricky.table
        XCTAssertEqual(table.components(separatedBy: "\n").filter { $0.hasPrefix("|") }.allSatisfy {
            $0.components(separatedBy: " | ").count == 2 || $0.hasPrefix("|---")
        }, true)
        let parsed = CardReportFields.parse(table: table)
        XCTAssertEqual(parsed?.fingerprint.oid, "A|")
        XCTAssertEqual(parsed?.fingerprint.pnm, "x`|\\y")
        XCTAssertEqual(parsed?.fingerprint.prv, "12")            // control characters removed
    }

    func testParserRejectsBadInput() {
        let good = fields.table
        XCTAssertNil(CardReportFields.parse(table: ""))
        XCTAssertNil(CardReportFields.parse(table: good.replacingOccurrences(of: "| Product name |", with: "| Name |")))
        XCTAssertNil(CardReportFields.parse(table: good.replacingOccurrences(of: "| 2 |", with: "| two |")))
        XCTAssertNil(CardReportFields.parse(table: good.replacingOccurrences(of: "| builtIn |", with: "| sideways |")))
        XCTAssertNil(CardReportFields.parse(table: good + "\n| Serial number | 0x9a3c51e7 |"))   // unknown key
        XCTAssertNil(CardReportFields.parse(table: good.replacingOccurrences(of: "| SD16G |", with: "| 0x9a3c51e7 |")))
        XCTAssertNil(CardReportFields.parse(table: good.replacingOccurrences(of: "| 3.0 |", with: "| 3.0 | extra |")))
        // Missing a required row.
        let noRevision = good.components(separatedBy: "\n").filter { !$0.hasPrefix("| Revision") }.joined(separator: "\n")
        XCTAssertNil(CardReportFields.parse(table: noRevision))
    }

    func testParserFindsTheTableInsideAnIssueBody() {
        let body = "### Card report\n\n" + fields.table + "\n\n### Where did you buy it?\n\nAmazon | UK"
        XCTAssertEqual(CardReportFields.parse(table: body), fields)
    }

    // MARK: - URL

    func testURLShape() throws {
        let (url, shortened) = CardReportLink.url(for: fields, repo: "darrylmorley/whatsd")
        XCTAssertFalse(shortened)
        XCTAssertEqual(url.host, "github.com")
        XCTAssertEqual(url.path, "/darrylmorley/whatsd/issues/new")
        let query = decodedQuery(url)
        XCTAssertEqual(query["template"], "card-report.yml")
        XCTAssertEqual(query["labels"], "card-report")
        XCTAssertEqual(query["title"], "[Card Report] SD16G")
        // The title isn't table-escaped.
        let piped = CardReportFields(fingerprint: CardModelFingerprint(mid: 1, oid: "AB", pnm: "A|B", prv: "1"),
                                     reader: .builtIn)
        XCTAssertEqual(decodedQuery(CardReportLink.url(for: piped).url)["title"], "[Card Report] A|B")
        XCTAssertEqual(CardReportFields.parse(table: try XCTUnwrap(query["report"])), fields)
        XCTAssertLessThanOrEqual(url.absoluteString.count, CardReportLink.maximumLength)
    }

    func testAWorstCaseCardIsShortenedButKeepsTheFingerprint() throws {
        let long = String(repeating: "|`\\", count: 2000)
        let worst = CardReportFields(
            fingerprint: CardModelFingerprint(mid: 255, oid: "ZZ", pnm: "ABCDE", prv: "9.9"),
            manufacturer: long, advertisedBytes: .max, printedClass: long, reader: .unknown,
            appVersion: long, speed: speed, capacityTest: .fake)
        let (url, shortened) = CardReportLink.url(for: worst)
        XCTAssertTrue(shortened)
        XCTAssertLessThanOrEqual(url.absoluteString.count, CardReportLink.maximumLength)
        let parsed = try XCTUnwrap(CardReportFields.parse(table: try XCTUnwrap(decodedQuery(url)["report"])))
        XCTAssertEqual(parsed.fingerprint, worst.fingerprint)
        XCTAssertEqual(parsed.reader, .unknown)
    }

    // MARK: - Printed grades (criteria 26-28)

    private func withGrades(_ grades: PrintedGrades?) -> CardReportFields {
        CardReportFields(card: card, appVersion: nil, speed: nil, capacityTest: .none, savedGrades: grades)!
    }

    func testSavedGradesFollowTheMacOSClass() {
        let f = withGrades(PrintedGrades(uhs: .u3, video: .v30, app: .a2))
        XCTAssertEqual(f.printedClass, "Class 10 U3 V30 A2")
        XCTAssertTrue(f.table.contains("| Printed class | Class 10 U3 V30 A2 |"), f.table)
        XCTAssertFalse(f.table.contains(serial))
    }

    func testNoOrEmptySavedGradesLeaveItUnchanged() {
        XCTAssertEqual(withGrades(nil).printedClass, "Class 10")
        XCTAssertEqual(withGrades(PrintedGrades()).printedClass, "Class 10")
    }

    func testGradesWithoutMacOSClass() {
        var c = card; c.printedSpeedClass = nil
        let f = CardReportFields(card: c, appVersion: nil, speed: nil, capacityTest: .none,
                                 savedGrades: PrintedGrades(video: .v30))!
        XCTAssertEqual(f.printedClass, "V30")
    }

    // Property: the table parses back with the same printed class and grades.
    func testTableRoundTripWithEveryGradeCombination() {
        for u in [nil, SpeedClass.u1, .u3] {
            for v in [nil, SpeedClass.v6, .v30, .v90] {
                for a in [nil, SpeedClass.a1, .a2] {
                    let grades = PrintedGrades(uhs: u, video: v, app: a)
                    let f = withGrades(grades)
                    let parsed = CardReportFields.parse(table: f.table)
                    XCTAssertEqual(parsed?.printedClass, f.printedClass)
                    XCTAssertEqual(parsed.flatMap { $0.printedClass.map { PrintedGrades.parse($0).grades } }, grades)
                }
            }
        }
    }

    // Criterion 26: the pre-filled issue URL carries the ticked grades, no serial.
    func testReportURLCarriesTickedGrades() {
        let f = withGrades(PrintedGrades(uhs: .u3, video: .v30, app: .a2))
        let text = decodedQuery(CardReportLink.url(for: f).url).values.joined(separator: "\n")
        XCTAssertTrue(text.contains("| Printed class | Class 10 U3 V30 A2 |"), text)
        XCTAssertFalse(text.contains(serial), text)
    }
}
