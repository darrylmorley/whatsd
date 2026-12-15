import XCTest
@testable import WhatSDCore

final class BusModeTests: XCTestCase {
    // Criterion 2: Apple's strings → display names.
    func testModeMapping() {
        let rows: [(String, String)] = [
            ("UHS: SDR12", "UHS-I SDR12"),
            ("UHS: SDR25", "UHS-I SDR25"),
            ("UHS: SDR50", "UHS-I SDR50"),
            ("UHS: DDR50", "UHS-I DDR50"),
            ("UHS: SDR104", "UHS-I SDR104"),
            (BusMode.appleHighSpeed, "High Speed"),
            (BusMode.appleDefaultSpeed, "Default Speed"),
            ("UHS-II: FD156", "UHS-II: FD156"),
            ("Something New", "Something New"),
        ]
        for (apple, shown) in rows {
            XCTAssertEqual(BusMode(apple: apple)?.displayName, shown, apple)
        }
    }

    func testEmptyOrMissingModeIsNil() {
        XCTAssertNil(BusMode(apple: nil))
        XCTAssertNil(BusMode(apple: ""))
        XCTAssertNil(BusMode(apple: "   "))
    }

    // Criterion 9: top speed per mode; unmapped → nil.
    func testTopSpeed() {
        let rows: [(String, Double?)] = [
            (BusMode.appleDefaultSpeed, 12.5),
            (BusMode.appleHighSpeed, 25),
            ("UHS: SDR12", 12.5),
            ("UHS: SDR25", 25),
            ("UHS: SDR50", 50),
            ("UHS: DDR50", 50),
            ("UHS: SDR104", 104),
            ("UHS: SDR999", nil),
            ("UHS-II: FD156", nil),
        ]
        for (apple, speed) in rows {
            XCTAssertEqual(BusMode(apple: apple)?.topSpeedMBps, speed, apple)
        }
    }

    // Criterion 4: isUHS from the mode string.
    func testIsUHS() {
        XCTAssertEqual(BusMode(apple: "UHS: SDR50")?.isUHS, true)
        XCTAssertEqual(BusMode(apple: "UHS: SDR999")?.isUHS, true)
        XCTAssertEqual(BusMode(apple: BusMode.appleHighSpeed)?.isUHS, false)
        XCTAssertEqual(BusMode(apple: BusMode.appleDefaultSpeed)?.isUHS, false)
        XCTAssertNil(BusMode(apple: "UHS-II: FD156")?.isUHS)
        XCTAssertNil(BusMode(apple: "Mystery")?.isUHS)
    }

    // Criterion 10: the shipped table is empty, so no row.
    func testCardBestModeEmptyTableGivesNoRow() {
        let link = SDCardLink(highestSpeedMode: 2, speedMode: "UHS: SDR50")
        XCTAssertNil(BusMode.cardBestModeRow(for: link))
    }

    // Checkpoint 2: two cards (SMI, Samsung GF8S5) report 3 while running SDR104.
    func testShippedTableMapsThreeToSDR104() {
        XCTAssertEqual(BusMode.cardBestModeTable, [3: .sdr104])
        let link = SDCardLink(highestSpeedMode: 3, speedMode: "UHS: SDR104")
        XCTAssertEqual(BusMode.cardBestModeRow(for: link), "UHS-I SDR104")
    }

    func testCardBestModeSeededTable() {
        let table: [Int: BusMode] = [3: .sdr104, 2: .sdr50]
        let slower = SDCardLink(highestSpeedMode: 3, speedMode: "UHS: SDR50")
        XCTAssertEqual(BusMode.cardBestModeRow(for: slower, table: table), "UHS-I SDR104 (the slot limits it)")
        let same = SDCardLink(highestSpeedMode: 2, speedMode: "UHS: SDR50")
        XCTAssertEqual(BusMode.cardBestModeRow(for: same, table: table), "UHS-I SDR50")
        let capsOnly = SDCardLink(speedMode: "UHS: SDR50", cardSpeedCapabilities: 3)
        XCTAssertEqual(BusMode.cardBestModeRow(for: capsOnly, table: table), "UHS-I SDR104 (the slot limits it)")
        let unknown = SDCardLink(highestSpeedMode: 9, speedMode: "UHS: SDR50")
        XCTAssertNil(BusMode.cardBestModeRow(for: unknown, table: table))
    }

    // Criterion 11: slot-limit note at ≥ 90% of top speed.
    func testSlotLimitNote() {
        XCTAssertEqual(BusMode.slotLimitNote(readMBps: 45, topSpeedMBps: 50),
                       "Read speed is at the slot\u{2019}s limit (50 MB/s); the card may be faster.")
        XCTAssertNil(BusMode.slotLimitNote(readMBps: 44.9, topSpeedMBps: 50))
        XCTAssertNil(BusMode.slotLimitNote(readMBps: 45, topSpeedMBps: nil))
        XCTAssertEqual(BusMode.slotLimitNote(readMBps: 12, topSpeedMBps: 12.5),
                       "Read speed is at the slot\u{2019}s limit (12.5 MB/s); the card may be faster.")
    }
}
