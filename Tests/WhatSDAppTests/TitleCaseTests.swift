import XCTest
@testable import WhatSDApp
import WhatSDCore

/// WhatX family rule: titles, labels and short status phrases are in title
/// case; sentences stay in sentence case.
final class TitleCaseTests: XCTestCase {
    func testCardCountIsAStatusPhrase() {
        XCTAssertEqual(ContentView.cardCountLine(0), "No SD Card Inserted")
        XCTAssertEqual(ContentView.cardCountLine(1), "1 Card Inserted")
        XCTAssertEqual(ContentView.cardCountLine(3), "3 Cards Inserted")
    }

    func testConnectionLabels() {
        XCTAssertEqual(CardView.connectionLabel(.builtIn), "Built-in Slot")
        XCTAssertEqual(CardView.connectionLabel(.usb), "USB Reader (Card Registers Hidden)")
        XCTAssertEqual(CardView.connectionLabel(.unknown), "Unknown Connection")
    }

    /// Rule 20: a banner's bold title line is a title even with a verb.
    func testUpdateBannerTitleIsTitleCase() {
        XCTAssertEqual(UpdateBanner.title(version: "1.2.0"), "WhatSD 1.2.0 Is Available")
    }

    /// Alert titles are box titles (rule 20); their bodies stay sentences.
    func testUpdateAlertTitles() {
        XCTAssertEqual(UpdateChecker.AlertTitle.checkFailed, "Couldn\u{2019}t Check for Updates")
        XCTAssertEqual(UpdateChecker.AlertTitle.upToDate, "You\u{2019}re Up to Date")
        XCTAssertEqual(UpdateChecker.AlertTitle.available(version: "1.2.0"), "WhatSD 1.2.0 Is Available")
    }
}
