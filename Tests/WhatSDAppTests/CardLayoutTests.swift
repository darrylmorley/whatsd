import XCTest
@testable import WhatSDApp
@testable import WhatSDCore

/// The order of the top of a card: header, then its volumes, then the tiles.
final class CardLayoutTests: XCTestCase {
    static func card(volumes: [SDCardVolume]) -> SDCard {
        SDCard(productName: "SA16G", connection: .builtIn, volumes: volumes)
    }

    func testVolumesSitBetweenTheHeaderAndTheTiles() {
        let card = Self.card(volumes: [SDCardVolume(name: "NIKON D3200")])
        XCTAssertEqual(CardView.topSections(for: card), [.header, .volumes, .tiles])
    }

    func testSeveralVolumesShareOneSection() {
        let card = Self.card(volumes: [SDCardVolume(name: "A"), SDCardVolume(name: "B")])
        XCTAssertEqual(CardView.topSections(for: card), [.header, .volumes, .tiles])
    }

    func testNoVolumeLeavesNoSection() {
        XCTAssertEqual(CardView.topSections(for: Self.card(volumes: [])), [.header, .tiles])
    }

    /// Each section after the header sits below the card's shared rule, so
    /// header, volumes and tiles read as separate sections (Darryl).
    func testSectionsAfterTheHeaderHaveARuleAbove() {
        XCTAssertFalse(CardView.TopSection.header.ruleAbove)
        XCTAssertTrue(CardView.TopSection.volumes.ruleAbove)
        XCTAssertTrue(CardView.TopSection.tiles.ruleAbove)
    }

    /// The detail rows (Manufacturer, Link, Serial) sit below a rule too, so
    /// the tiles and the rows read as two blocks (Darryl).
    func testDetailRowsHaveARuleAbove() {
        XCTAssertTrue(CardView.detailRowsRuleAbove)
    }
}
