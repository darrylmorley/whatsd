import XCTest
import SwiftUI
@testable import WhatSDApp

/// The Card Catalogue's model list moves its selection with the arrow keys
/// (it lost that when it stopped being a List).
final class CatalogueKeyboardTests: XCTestCase {
    func testArrowKeysMoveTheSelection() {
        let ids = ["a", "b", "c"]
        XCTAssertEqual(CatalogueView.moved(nil, in: ids, direction: .down), "a")
        XCTAssertEqual(CatalogueView.moved(nil, in: ids, direction: .up), "a")
        XCTAssertEqual(CatalogueView.moved("a", in: ids, direction: .down), "b")
        XCTAssertEqual(CatalogueView.moved("b", in: ids, direction: .up), "a")
        XCTAssertEqual(CatalogueView.moved("c", in: ids, direction: .down), "c")   // stays at the end
        XCTAssertEqual(CatalogueView.moved("a", in: ids, direction: .up), "a")     // stays at the top
        XCTAssertEqual(CatalogueView.moved("b", in: ids, direction: .left), "b")   // left/right do nothing
        XCTAssertEqual(CatalogueView.moved("gone", in: ids, direction: .down), "a")
        XCTAssertNil(CatalogueView.moved(nil, in: [String](), direction: .down))
    }
}
