import XCTest
import WhatSDAppKit

final class MeterTests: XCTestCase {
    func testFillIsTheShareOfTheWidth() {
        XCTAssertEqual(WSMeter.fillWidth(fraction: 0.5, total: 300), 150)
        XCTAssertEqual(WSMeter.fillWidth(fraction: 1, total: 300), 300)
    }

    func testTinyShareKeepsAVisibleSliver() {
        XCTAssertEqual(WSMeter.fillWidth(fraction: 0.001, total: 300), WSMeter.height)
    }

    func testNothingUsedShowsNoFill() {
        XCTAssertEqual(WSMeter.fillWidth(fraction: 0, total: 300), 0)
    }

    func testOutOfRangeFractionsClamp() {
        XCTAssertEqual(WSMeter.fillWidth(fraction: 1.4, total: 300), 300)
        XCTAssertEqual(WSMeter.fillWidth(fraction: -0.2, total: 300), 0)
    }

    func testNearlyFullTurnsCautionAtNinetyPercent() {
        XCTAssertEqual(WSMeter.tone(for: 0.89), .info)
        XCTAssertEqual(WSMeter.tone(for: 0.9), .caution)
        XCTAssertEqual(WSMeter.tone(for: 1), .caution)
    }

    func testMeterMotionIsOffUnderReduceMotion() {
        XCTAssertNil(WSMotion.meter(true))
        XCTAssertNotNil(WSMotion.meter(false))
    }

    /// The orange caution state is colour only, so it is also spoken.
    func testNearlyFullIsSpoken() {
        XCTAssertEqual(WSMeter.spokenText("1 GB used, 9 GB free", fraction: 0.1), "1 GB used, 9 GB free")
        XCTAssertEqual(WSMeter.spokenText("9.5 GB used, 0.5 GB free", fraction: 0.95),
                       "9.5 GB used, 0.5 GB free, nearly full")
    }
}
