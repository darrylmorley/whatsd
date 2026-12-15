import XCTest
@testable import WhatSDCore

final class BusSectionTests: XCTestCase {
    private func card(_ connection: ReaderConnection, mode: String? = "UHS: SDR50", caps: Int? = nil) -> SDCard {
        SDCard(connection: connection,
               link: SDCardLink(busWidth: 4, highestSpeedMode: caps, speedMode: mode, clockMHz: 100))
    }

    private func pairs(_ rows: BusSectionRows?) -> [String] {
        rows?.rows.map { "\($0.label)=\($0.value)" } ?? []
    }

    func testBuiltInSDR50() {
        XCTAssertEqual(pairs(BusSectionRows.make(for: card(.builtIn))),
                       ["Bus mode=UHS-I SDR50", "Bus top speed=50 MB/s"])
    }

    func testHiddenForUSBAndUnknownReaders() {
        XCTAssertNil(BusSectionRows.make(for: card(.usb)))
        XCTAssertNil(BusSectionRows.make(for: card(.unknown)))
    }

    func testUnmappedModeHasNoTopSpeed() {
        XCTAssertEqual(pairs(BusSectionRows.make(for: card(.builtIn, mode: "UHS-II: FD156"))),
                       ["Bus mode=UHS-II: FD156"])
        XCTAssertNil(BusSectionRows.make(for: card(.builtIn, mode: nil)))
    }

    func testBestModeOnlyWhenMapped() {
        XCTAssertEqual(pairs(BusSectionRows.make(for: card(.builtIn, caps: 9))).count, 2)
        XCTAssertEqual(pairs(BusSectionRows.make(for: card(.builtIn, caps: 3), bestModeTable: [3: .sdr104])).last,
                       "Card\u{2019}s best mode=UHS-I SDR104 (the slot limits it)")
    }
}
