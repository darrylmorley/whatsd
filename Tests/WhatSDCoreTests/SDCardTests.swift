import XCTest
@testable import WhatSDCore

final class SDCardTests: XCTestCase {
    func testManufacturerDisplayKnown() {
        let card = SDCard(manufacturerID: 0x03)
        XCTAssertEqual(card.manufacturerDisplay, "SanDisk (0x3)")
    }

    func testManufacturerDisplayUnrecognised() {
        let card = SDCard(manufacturerID: 0x22)
        XCTAssertEqual(card.manufacturerDisplay, "0x22 (unrecognised)")
    }

    func testManufacturerDisplayNilWhenNoMID() {
        XCTAssertNil(SDCard().manufacturerDisplay)
    }

    func testKernelSourcedManufacturerIDs() {
        // SD-confirmed entries added from the Linux kernel.
        XCTAssertEqual(ManufacturerRegistry.shared.name(for: 0x09), "ATP")
        XCTAssertEqual(ManufacturerRegistry.shared.name(for: 0x27), "Apacer")  // was wrongly "Phison"
        XCTAssertEqual(ManufacturerRegistry.shared.name(for: 0x5d), "Swissbit")
        // eMMC-only IDs must NOT be present (different registry from SD).
        XCTAssertNil(ManufacturerRegistry.shared.name(for: 0x11))  // Toshiba eMMC
        XCTAssertNil(ManufacturerRegistry.shared.name(for: 0x15))  // Samsung eMMC
        // The fake's MID stays unrecognised.
        XCTAssertNil(ManufacturerRegistry.shared.name(for: 0x22))
    }

    func testIdentityPrefersBSDName() {
        let card = SDCard(bsdName: "disk12")
        XCTAssertEqual(card.id, "disk12")
    }

    func testIdentityFallsBackToConnectionAndFingerprint() {
        let card = SDCard(productName: "X", connection: .usb)
        XCTAssertTrue(card.id.hasPrefix("usb:"))
    }

    func testFormatCapacity() {
        XCTAssertEqual(formatCapacity(123_660_664_832), "123.66 GB")
    }
}

final class SDCardLinkSummaryTests: XCTestCase {
    func testFullSummaryFromAppleValues() {
        let link = SDCardLink(busVoltageMV: 3300, baseFrequencyMHz: 50, busWidth: 4,
                              speedMode: "UHS: SDR50", clockMHz: 100)
        XCTAssertEqual(link.summary, "UHS-I SDR50, 100 MHz, 4-bit")
        XCTAssertEqual(link.isUHSActive, true)
    }

    func testModeMissingShowsClockAndWidth() {
        XCTAssertEqual(SDCardLink(busVoltageMV: 3300, baseFrequencyMHz: 50, busWidth: 4).summary, "50 MHz, 4-bit")
        XCTAssertEqual(SDCardLink(busWidth: 4).summary, "4-bit")
        XCTAssertNil(SDCardLink(busVoltageMV: 3300).summary)
        XCTAssertNil(SDCardLink(busVoltageMV: 3300).isUHSActive)
    }

    func testClockPrefersCalculatedOverBase() {
        XCTAssertEqual(SDCardLink(baseFrequencyMHz: 50, clockMHz: 100).displayClockMHz, 100)
        XCTAssertEqual(SDCardLink(baseFrequencyMHz: 50).displayClockMHz, 50)
    }

    func testHighSpeedModeIsNotUHS() {
        let link = SDCardLink(busVoltageMV: 3300, busWidth: 4, speedMode: BusMode.appleHighSpeed, clockMHz: 50)
        XCTAssertEqual(link.summary, "High Speed, 50 MHz, 4-bit")
        XCTAssertEqual(link.isUHSActive, false)
    }

    // Property: voltage never shows, "not UHS" never shows, and "UHS" only
    // appears when the mode says so.
    func testSummaryPropertyOverRandomLinks() {
        var rng = SystemRandomNumberGenerator()
        let modes: [String?] = [nil, "", "UHS: SDR50", "UHS: SDR104", BusMode.appleHighSpeed,
                                BusMode.appleDefaultSpeed, "Weird"]
        for _ in 0..<500 {
            let mode = modes.randomElement(using: &rng)!
            let link = SDCardLink(
                busVoltageMV: [nil, 1800, 3300].randomElement(using: &rng)!,
                baseFrequencyMHz: [nil, 25, 50, 208].randomElement(using: &rng)!,
                busWidth: [nil, 1, 4].randomElement(using: &rng)!,
                speedMode: mode,
                clockMHz: [nil, 50, 100, 208].randomElement(using: &rng)!
            )
            guard let text = link.summary else { continue }
            XCTAssertFalse(text.contains("not UHS"), text)
            XCTAssertNil(text.range(of: #"[0-9.]+ ?V\b"#, options: .regularExpression), text)
            if text.contains("UHS") { XCTAssertTrue(mode?.contains("UHS") == true, text) }
        }
    }

    func testLegacySummaryDetection() {
        XCTAssertTrue(SDCardLink.isLegacySummary("High Speed (50 MHz, 4-bit) at 3.3 V, not UHS"))
        XCTAssertTrue(SDCardLink.isLegacySummary("UHS-I (208 MHz, 4-bit) at 1.8 V"))
        XCTAssertFalse(SDCardLink.isLegacySummary("UHS-I SDR50, 100 MHz, 4-bit"))
        XCTAssertFalse(SDCardLink.isLegacySummary("50 MHz, 4-bit"))
    }
}
