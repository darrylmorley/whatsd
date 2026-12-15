import XCTest
@testable import WhatSDApp

@MainActor
final class WindowTitleTests: XCTestCase {
    func testEveryTestWindowHasItsOwnTitle() {
        for id in AppDelegate.testWindowIDs {
            XCTAssertNotEqual(AppDelegate.windowTitle(for: id), "WhatSD", id)
        }
        XCTAssertEqual(AppDelegate.windowTitle(for: "speed"), "Speed Test")
    }
}
