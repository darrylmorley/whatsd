import XCTest
@testable import WhatSDCore

final class VolumeUsageTests: XCTestCase {
    func testUsedFractionFromSizeAndFree() throws {
        let v = SDCardVolume(sizeInBytes: 15_480_000_000, freeSpaceInBytes: 12_690_000_000)
        XCTAssertEqual(try XCTUnwrap(v.usedFraction), 2_790.0 / 15_480.0, accuracy: 1e-9)
    }

    func testEmptyAndFullVolumes() {
        XCTAssertEqual(SDCardVolume(sizeInBytes: 100, freeSpaceInBytes: 100).usedFraction, 0)
        XCTAssertEqual(SDCardVolume(sizeInBytes: 100, freeSpaceInBytes: 0).usedFraction, 1)
    }

    func testUnknownSizeOrFreeHasNoFraction() {
        XCTAssertNil(SDCardVolume(sizeInBytes: 100).usedFraction)
        XCTAssertNil(SDCardVolume(freeSpaceInBytes: 100).usedFraction)
        XCTAssertNil(SDCardVolume(sizeInBytes: 0, freeSpaceInBytes: 0).usedFraction)
    }

    /// Free space reported above the size (seen on some file systems) clamps
    /// to empty rather than going negative.
    func testFreeAboveSizeClampsToZero() {
        XCTAssertEqual(SDCardVolume(sizeInBytes: 100, freeSpaceInBytes: 120).usedFraction, 0)
    }
}
