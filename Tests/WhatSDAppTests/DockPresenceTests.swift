import XCTest
@testable import WhatSDApp

/// Which open windows make WhatSD a regular app (Cmd-Tab and a Dock icon).
final class DockPresenceTests: XCTestCase {
    private typealias W = DockPresence.WindowInfo

    @MainActor
    func testAnOpenPopOutWindowMakesItRegular() {
        XCTAssertTrue(DockPresence.wantsRegular([W(isVisible: true, isTitled: true, isPanel: false)]))
    }

    @MainActor
    func testNoWindowsStaysAccessory() {
        XCTAssertFalse(DockPresence.wantsRegular([]))
    }

    @MainActor
    func testClosedWindowsThePopoverAndAlertsDontCount() {
        XCTAssertFalse(DockPresence.wantsRegular([
            W(isVisible: false, isTitled: true, isPanel: false),   // closed pop-out
            W(isVisible: true, isTitled: false, isPanel: false),   // the popover
            W(isVisible: true, isTitled: true, isPanel: true),     // an alert
        ]))
    }

    @MainActor
    func testAMinimizedPopOutKeepsItRegular() {
        // Going accessory would remove the Dock tile, the only way back to it.
        XCTAssertTrue(DockPresence.wantsRegular([
            W(isVisible: false, isTitled: true, isPanel: false, isMiniaturized: true),
        ]))
    }
}
