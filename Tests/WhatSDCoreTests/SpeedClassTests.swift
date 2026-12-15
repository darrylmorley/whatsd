import XCTest
@testable import WhatSDCore

/// Parsing a printed speed class (free: it feeds the "Good for" guidance).
final class SpeedClassTests: XCTestCase {
    func testParsePrintedClasses() {
        XCTAssertEqual(SpeedClass.parse("Class 10"), .c10)
        XCTAssertEqual(SpeedClass.parse("class 2"), .c2)
        XCTAssertEqual(SpeedClass.parse("C10"), .c10)
        XCTAssertEqual(SpeedClass.parse("u3"), .u3)
        XCTAssertEqual(SpeedClass.parse("V30"), .v30)
        XCTAssertEqual(SpeedClass.parse("A2"), .a2)
        XCTAssertNil(SpeedClass.parse("Class 3"))    // Apple's unreliable string; not a real class
        XCTAssertNil(SpeedClass.parse("V15"))
        XCTAssertNil(SpeedClass.parse(""))
    }
}
