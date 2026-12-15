import XCTest
import AppKit
@testable import WhatSDApp
@testable import WhatSDCore

/// Fixes from the Format Card branch review (8 Dec).
@MainActor
final class FormatReviewFixTests: XCTestCase {
    /// Closing the Format window lets go of the window and its model; closing
    /// another window doesn't.
    func testFormatSlotEmptiesWhenItsWindowCloses() throws {
        let (card, candidate) = FormatWindowSizeTests.card()
        let slot = FormatWindowSlot()
        let window = NSWindow()
        window.isReleasedWhenClosed = false
        slot.window = window
        slot.model = FormatCardModel.preview(card: card, candidate: candidate, phase: .formatted(volumeName: "X"))

        let other = NSWindow()
        other.isReleasedWhenClosed = false
        slot.closed(other)
        XCTAssertNotNil(slot.window)
        XCTAssertNotNil(slot.model)

        slot.closed(window)
        XCTAssertNil(slot.window)
        XCTAssertNil(slot.model)
    }

    /// "3 of 10 reports": a value, so not title case.
    func testFakeCapacityValueIsLowerCase() {
        XCTAssertEqual(CatalogueDetail.fakeCapacityValue(3, of: 10), "3 of 10 reports")
    }

    /// During an erase the slot keeps its model, whatever closes the window,
    /// so quitting stays blocked until diskutil finishes.
    func testFormatSlotKeepsItsModelDuringAnErase() {
        let (card, candidate) = FormatWindowSizeTests.card()
        let slot = FormatWindowSlot()
        let window = NSWindow()
        window.isReleasedWhenClosed = false
        slot.window = window
        slot.model = FormatCardModel.preview(card: card, candidate: candidate, phase: .formatting)
        slot.closed(window)
        XCTAssertEqual(slot.model?.phase, .formatting)
    }

    func testFakeCapacityValueForOneReport() {
        XCTAssertEqual(CatalogueDetail.fakeCapacityValue(1, of: 1), "1 of 1 report")
    }
}
