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
