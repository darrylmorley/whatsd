import XCTest
@testable import WhatSDCore

final class PrintedGradesTests: XCTestCase {
    private func g(_ u: SpeedClass? = nil, _ v: SpeedClass? = nil, _ a: SpeedClass? = nil) -> PrintedGrades {
        PrintedGrades(uhs: u, video: v, app: a)
    }

    // MARK: - Parsing (spec "Grade text parsing")

    func testParseFullText() {
        let parsed = PrintedGrades.parse("Class 10 U3 V30 A2")
        XCTAssertEqual(parsed.speed, .c10)
        XCTAssertEqual(parsed.grades, g(.u3, .v30, .a2))
    }

    func testParseLowercaseClassAndJunk() {
        let parsed = PrintedGrades.parse("class 10  hello U1 ?? A1")
        XCTAssertEqual(parsed.speed, .c10)
        XCTAssertEqual(parsed.grades, g(.u1, nil, .a1))
    }

    func testHigherGradeWinsInAFamily() {
        XCTAssertEqual(PrintedGrades.parse("U1 U3").grades, g(.u3))
        XCTAssertEqual(PrintedGrades.parse("V90 V10").grades, g(nil, .v90))
        XCTAssertEqual(PrintedGrades.parse("Class 4 Class 10").speed, .c10)
    }

    func testParseEmptyAndNonsense() {
        XCTAssertEqual(PrintedGrades.parse("").grades, g())
        XCTAssertNil(PrintedGrades.parse("Class").speed)
        XCTAssertEqual(PrintedGrades.parse("U5 V7 Class X").grades, g())
    }

    func testTextOrderIsUVA() {
        XCTAssertEqual(g(.u3, .v30, .a2).text, "U3 V30 A2")
        XCTAssertEqual(g(nil, nil, .a1).text, "A1")
        XCTAssertEqual(g().text, "")
    }

    // Property: every combination survives text → parse, and Codable.
    func testRoundTripEveryCombination() throws {
        for u in [nil, SpeedClass.u1, .u3] {
            for v in [nil, SpeedClass.v6, .v10, .v30, .v60, .v90] {
                for a in [nil, SpeedClass.a1, .a2] {
                    let grades = g(u, v, a)
                    XCTAssertEqual(PrintedGrades.parse(grades.text).grades, grades)
                    XCTAssertEqual(PrintedGrades.parse("Class 10 " + grades.text).grades, grades)
                    let data = try JSONEncoder().encode(grades)
                    XCTAssertEqual(try JSONDecoder().decode(PrintedGrades.self, from: data), grades)
                }
            }
        }
    }

    func testCodableStoresRawValues() throws {
        let json = String(decoding: try JSONEncoder().encode(g(.u3, nil, .a2)), as: UTF8.self)
        XCTAssertTrue(json.contains("\"U3\""), json)
        XCTAssertTrue(json.contains("\"A2\""), json)
    }

    func testOptionsPerFamily() {
        XCTAssertEqual(PrintedGrades.options(.uhs), [.u1, .u3])
        XCTAssertEqual(PrintedGrades.options(.video), [.v6, .v10, .v30, .v60, .v90])
        XCTAssertEqual(PrintedGrades.options(.app), [.a1, .a2])
    }

    // MARK: - Printed row (criteria 12, 16, 19, 20)

    private func cat(_ grades: PrintedGrades, _ n: Int) -> CatalogueGrades {
        CatalogueGrades(grades: grades, reportCount: n)
    }

    func testSavedGradesSayYouEnteredThese() {
        let row = PrintedRow.make(saved: g(.u3, .v30, .a2), catalogue: nil, canEdit: true)
        XCTAssertEqual(row?.chips, [.u3, .v30, .a2])
        XCTAssertEqual(row?.note, "You entered these.")
    }

    func testCatalogueOnly() {
        let row = PrintedRow.make(saved: nil, catalogue: cat(g(.u1, .v10), 3), canEdit: false)
        XCTAssertEqual(row?.chips, [.u1, .v10])
        XCTAssertEqual(row?.note, "From 3 reports of this model.")
        XCTAssertEqual(PrintedRow.make(saved: nil, catalogue: cat(g(.u1), 1), canEdit: false)?.note,
                       "From 1 report of this model.")
    }

    func testNothingKnown() {
        XCTAssertNil(PrintedRow.make(saved: nil, catalogue: nil, canEdit: false))
        XCTAssertNil(PrintedRow.make(saved: nil, catalogue: cat(g(), 0), canEdit: false))
        let notSet = PrintedRow.make(saved: nil, catalogue: nil, canEdit: true)
        XCTAssertEqual(notSet?.chips, [])
        XCTAssertNil(notSet?.note)
    }

    func testSavedDiffersFromCatalogue() {
        let row = PrintedRow.make(saved: g(.u3, .v30, .a2), catalogue: cat(g(.u1, .v10), 3), canEdit: true)
        XCTAssertEqual(row?.note, "You entered these. 3 reports of this model say U1 V10.")
        let one = PrintedRow.make(saved: g(.u3), catalogue: cat(g(.u1), 1), canEdit: true)
        XCTAssertEqual(one?.note, "You entered these. 1 report of this model says U1.")
    }

    func testSavedMatchesCatalogueInItsFamilies() {
        // Catalogue left V out on a tie: the user's V30 is not a difference.
        let row = PrintedRow.make(saved: g(.u1, .v30), catalogue: cat(g(.u1), 4), canEdit: true)
        XCTAssertEqual(row?.note, "You entered these.")
    }

    func testSavedNoneDiffersFromCatalogueGrade() {
        let row = PrintedRow.make(saved: g(nil, .v10), catalogue: cat(g(.u1, .v10), 2), canEdit: true)
        XCTAssertEqual(row?.note, "You entered these. 2 reports of this model say U1 V10.")
    }

    func testSavedAllNoneReadsNotSet() {
        let row = PrintedRow.make(saved: g(), catalogue: nil, canEdit: true)
        XCTAssertEqual(row?.chips, [])
        XCTAssertNil(row?.note)
    }
}
