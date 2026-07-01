import XCTest
@testable import WhatSDCore

final class CounterfeitTests: XCTestCase {
    func testRepeatingSerialIsLowEntropy() {
        XCTAssertTrue(isLowEntropySerial("0x26262626"))  // the live #EStora fake
        XCTAssertTrue(isLowEntropySerial("0x00000000"))
        XCTAssertTrue(isLowEntropySerial("0xffffffff"))
    }

    func testRandomSerialIsNotLowEntropy() {
        XCTAssertFalse(isLowEntropySerial("0x1a3f9c04"))
        XCTAssertFalse(isLowEntropySerial("0x26262627"))
    }

    // Regression: leading-zero serials. "0x0" is the all-zero serial (a classic
    // fake) and must flag; "0xff" is a genuine low serial and must NOT.
    func testLeadingZeroSerialsNormalized() {
        XCTAssertTrue(isLowEntropySerial("0x0"))           // all-zero fake
        XCTAssertTrue(isLowEntropySerial("0x00000000"))
        XCTAssertFalse(isLowEntropySerial("0xff"))         // 0x000000FF genuine
        XCTAssertFalse(isLowEntropySerial("0x000000ff"))
        XCTAssertFalse(isLowEntropySerial("0x1234"))       // 0x00001234 genuine
    }

    func testMalformedSerialsAreNotFlagged() {
        XCTAssertFalse(isLowEntropySerial(""))
        XCTAssertFalse(isLowEntropySerial("0x"))
        XCTAssertFalse(isLowEntropySerial("WXYZ"))
        XCTAssertFalse(isLowEntropySerial("0xGG"))
    }

    func testUnknownManufacturerAndPatternedSerialIsSuspect() {
        // Models the real #EStora card: MID 0x22 (unknown) + 0x26262626 serial.
        let card = SDCard(productName: "#EStora", manufacturerID: 0x22, serialNumber: "0x26262626")
        let assessment = assessCounterfeit(card)
        XCTAssertEqual(assessment.verdict, .suspect)
        XCTAssertEqual(assessment.reasons.count, 2)
    }

    func testKnownManufacturerWithRandomSerialIsGenuine() {
        let card = SDCard(productName: "Extreme Pro", manufacturerID: 0x03, serialNumber: "0x1a3f9c04")
        let assessment = assessCounterfeit(card)
        XCTAssertEqual(assessment.verdict, .genuine)
        XCTAssertTrue(assessment.reasons.isEmpty)
    }

    func testHiddenIdentityIsUnknown() {
        // A USB reader that exposed no identity at all.
        let card = SDCard(productName: "USB card reader", connection: .usb)
        XCTAssertEqual(assessCounterfeit(card).verdict, .unknown)
    }

    func testKnownMIDButImplausibleOIDIsSuspect() {
        // Known manufacturer, random serial, but a junk OID -> single reason.
        let card = SDCard(manufacturerID: 0x03, oemID: "#E", serialNumber: "0x1a3f9c04")
        let assessment = assessCounterfeit(card)
        XCTAssertEqual(assessment.verdict, .suspect)
        XCTAssertEqual(assessment.reasons.count, 1)
    }

    func testUndecodableOIDIsSuspect() {
        // Application ID present but it did not decode to printable letters
        // (oemID nil). Identity is otherwise clean, so this is the only reason.
        let card = SDCard(manufacturerID: 0x03, serialNumber: "0x1a3f9c04", applicationID: 0x0000)
        let assessment = assessCounterfeit(card)
        XCTAssertEqual(assessment.verdict, .suspect)
        XCTAssertEqual(assessment.reasons.count, 1)
    }

    func testPlausibleOID() {
        XCTAssertTrue(isPlausibleOID("TM"))   // Toshiba Memory
        XCTAssertTrue(isPlausibleOID("SD"))
        XCTAssertFalse(isPlausibleOID("#E"))  // the fake's OID
        XCTAssertFalse(isPlausibleOID("T"))
        XCTAssertFalse(isPlausibleOID("TMS"))
    }

    func testManufacturerNameResolvesFromMID() {
        let card = SDCard(manufacturerID: 0x03)
        XCTAssertEqual(card.manufacturerName, "SanDisk")
    }

    func testModelFingerprintExcludesSerial() {
        let card = SDCard(
            productName: "#EStora",
            manufacturerID: 0x22,
            serialNumber: "0x26262626",
            productRevision: "0.7"
        )
        XCTAssertFalse(card.modelFingerprint.contains("26262626"))
        XCTAssertEqual(card.modelFingerprint, "34::#EStora:0.7")
    }
}
