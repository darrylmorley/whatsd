import XCTest
import SwiftUI
import AppKit
@testable import WhatSDApp
@testable import WhatSDCore
import WhatSDAppKit

/// The popover sizes to its content, so many cards or a large Text Size could
/// make it taller than the screen. It stops at the cap and scrolls instead.
@MainActor
final class PopoverHeightTests: XCTestCase {
    private var savedScale = 1.0

    override func setUp() { savedScale = FontScaleStore.shared.fontSize }
    override func tearDown() { FontScaleStore.shared.fontSize = savedScale; super.tearDown() }

    private func card(_ n: Int) -> SDCard {
        SDCard(productName: "CARD\(n)", manufacturerID: 0x03, connection: .builtIn,
               volumes: [SDCardVolume(name: "VOL\(n)", sizeInBytes: 32 << 30, freeSpaceInBytes: 8 << 30)])
    }

    private func height(cards: Int, screen: CGFloat, settings: Bool = false) -> CGFloat {
        let ui = UIState()
        ui.screenHeight = screen
        ui.showingSettings = settings
        let view = RootView(store: CardStore(previewCards: (0..<cards).map(card)), uiState: ui)
        let host = NSHostingController(rootView: view)
        host.view.layoutSubtreeIfNeeded()
        return host.view.fittingSize.height
    }

    func testManyCardsStopAtTheScreenCap() {
        let h = height(cards: 8, screen: 700)
        XCTAssertLessThanOrEqual(h, ContentView.maxHeight(screenHeight: 700) + 1)
        XCTAssertGreaterThan(h, 300, "collapsed instead of capped")
    }

    // Review: the header and footer grow with Text Size; the cap must still hold.
    func testLargestTextSizeStillStopsAtTheCap() {
        FontScaleStore.shared.fontSize = FontScaleStore.range.upperBound
        let h = height(cards: 8, screen: 700)
        XCTAssertLessThanOrEqual(h, ContentView.maxHeight(screenHeight: 700) + 1)
    }

    func testSettingsStopAtTheCapOnAShortScreen() {
        FontScaleStore.shared.fontSize = FontScaleStore.range.upperBound
        let h = height(cards: 1, screen: 450, settings: true)
        XCTAssertLessThanOrEqual(h, ContentView.maxHeight(screenHeight: 450) + 1)
    }

    func testOneCardStillSizesToItsContent() {
        let one = height(cards: 1, screen: 2000)
        let two = height(cards: 2, screen: 2000)
        XCTAssertGreaterThan(two, one + 50, "content no longer sets the height")
    }
}
