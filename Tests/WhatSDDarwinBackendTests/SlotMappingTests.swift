import XCTest
@testable import WhatSDDarwinBackend
import WhatSDCore

/// Fixtures captured verbatim from `ioreg -r -c AppleSDXCSlot -l` on real cards.
/// Numbers/bools mirror how IORegistryEntryCreateCFProperties bridges them.
enum SlotFixtures {
    /// The #EStora card: suspect (unknown MID 0x22, patterned serial, OID "#E").
    static let eStora: [String: Any] = [
        "Card Present": true,
        "Bus Voltage": 3300,
        "Base Frequency": 50,
        "Bus Width": 4,
        "Highest Speed Mode": 3,
        "Host Supports UHS-II": true,
        "Card Characteristics": [
            "Manufacturing Date": "2024-06",
            "Card Type": "SDXC",
            "Specification Version": "3.0",
            "Product Name": "Stora",
            "UHS-II Supported": false,
            "Write Protect Enabled": false,
            "Serial Number": 640034342,        // 0x26262626
            "Product Revision Level": "0.7",
            "Manufacturer ID": 34,             // 0x22
            "Application ID": 9029,            // 0x2345 -> "#E"
            "Speed Class": 4,                  // Class 10
            "Block Count": 241524736,
        ],
    ]

    /// A genuine Toshiba/Kioxia 16GB SDHC card (SA16G), from ioreg on 11 Dec 2026.
    static let toshiba: [String: Any] = [
        "Card Present": true,
        "Speed Mode": "UHS: SDR50",
        "Calculated Clock Frequency (MHz)": 100,
        "Bus Voltage": 3300,
        "Base Frequency": 50,
        "Bus Width": 4,
        "Highest Speed Mode": 2,
        "Host Supports UHS-II": true,
        "Card Characteristics": [
            "Manufacturing Date": "2017-08",
            "Card Type": "SDHC",
            "Specification Version": "3.0",
            "Product Name": "SA16G",
            "UHS-II Supported": false,
            "Write Protect Enabled": false,
            "Serial Number": 659285627,        // 0x274be67b
            "Product Revision Level": "2.7",
            "Manufacturer ID": 2,              // 0x02 Toshiba/Kioxia
            "Application ID": 21581,           // 0x544D -> "TM"
            "Speed Class": 4,                  // Class 10
            "Block Count": 30253056,
        ],
    ]
}

final class SlotMappingTests: XCTestCase {
    func testNoCardPresentMapsToNil() {
        XCTAssertNil(mapSlotProperties(["Card Present": false]))
    }

    func testEStoraMapping() {
        let card = mapSlotProperties(SlotFixtures.eStora)
        let unwrapped = try? XCTUnwrap(card)
        guard let card = unwrapped else { return XCTFail("expected a card") }

        XCTAssertEqual(card.productName, "Stora")
        XCTAssertEqual(card.manufacturerID, 0x22)
        XCTAssertEqual(card.oemID, "#E")
        XCTAssertEqual(card.serialNumber, "0x26262626")
        XCTAssertEqual(card.productRevision, "0.7")
        XCTAssertEqual(card.cardType, "SDXC")
        XCTAssertEqual(card.printedSpeedClass, "Class 10")
        XCTAssertEqual(card.writeProtectEnabled, false)
        XCTAssertEqual(card.connection, .builtIn)
        // Block count * 512 must match the byte capacity system_profiler reports.
        XCTAssertEqual(card.capacityInBytes, 123_660_664_832)
        XCTAssertEqual(card.link?.busVoltageMV, 3300)
        XCTAssertEqual(card.link?.cardSupportsUHSII, false)
        XCTAssertEqual(card.link?.hostSupportsUHSII, true)
        // The eStora dump predates the Speed Mode key: no mode, no UHS claim.
        XCTAssertNil(card.link?.isUHSActive)
        XCTAssertEqual(card.link?.summary, "50 MHz, 4-bit")
    }

    // Criterion 1: the SA16G in the built-in slot.
    func testSA16GLinkReadsSDR50() {
        let card = mapSlotProperties(SlotFixtures.toshiba)!
        XCTAssertEqual(card.link?.summary, "UHS-I SDR50, 100 MHz, 4-bit")
        XCTAssertEqual(card.link?.isUHSActive, true)
        XCTAssertEqual(card.link?.busMode?.topSpeedMBps, 50)
    }

    func testCardSpeedCapabilitiesRead() {
        var props = SlotFixtures.toshiba
        props["Card Speed Capabilities"] = 7
        XCTAssertEqual(mapSlotProperties(props)?.link?.cardSpeedCapabilities, 7)
    }

    func testToshibaMapping() {
        guard let card = mapSlotProperties(SlotFixtures.toshiba) else {
            return XCTFail("expected a card")
        }
        XCTAssertEqual(card.productName, "SA16G")
        XCTAssertEqual(card.manufacturerID, 0x02)
        XCTAssertEqual(card.manufacturerName, "Toshiba / Kioxia")
        XCTAssertEqual(card.oemID, "TM")
        XCTAssertEqual(card.serialNumber, "0x274be67b")
        XCTAssertEqual(card.cardType, "SDHC")
        XCTAssertEqual(card.capacityInBytes, 15_489_564_672)
    }

    // The whole point: the mapped cards drive the right verdicts.
    func testEStoraIsSuspectWithThreeReasons() {
        let card = mapSlotProperties(SlotFixtures.eStora)!
        let assessment = assessCounterfeit(card)
        XCTAssertEqual(assessment.verdict, .suspect)
        // Unknown MID + patterned serial + implausible OID.
        XCTAssertEqual(assessment.reasons.count, 3)
    }

    func testToshibaIsGenuine() {
        let card = mapSlotProperties(SlotFixtures.toshiba)!
        let assessment = assessCounterfeit(card)
        XCTAssertEqual(assessment.verdict, .genuine)
        XCTAssertTrue(assessment.reasons.isEmpty)
    }

    func testFormatSerialPadsLeadingZeros() {
        XCTAssertEqual(formatSerial(0), "0x00000000")
        XCTAssertEqual(formatSerial(255), "0x000000ff")
        XCTAssertEqual(formatSerial(0x274be67b), "0x274be67b")
    }

    // End-to-end regression for the serial-format bug: a card whose serial
    // register is all zeros must map to "0x00000000" and read SUSPECT, not pass.
    func testAllZeroSerialCardIsSuspect() {
        var characteristics = SlotFixtures.eStora["Card Characteristics"] as! [String: Any]
        characteristics["Serial Number"] = 0
        characteristics["Manufacturer ID"] = 0x03   // pretend a real maker
        characteristics["Application ID"] = 0x544D   // "TM", plausible OID
        var props = SlotFixtures.eStora
        props["Card Characteristics"] = characteristics

        let card = mapSlotProperties(props)!
        XCTAssertEqual(card.serialNumber, "0x00000000")
        let assessment = assessCounterfeit(card)
        XCTAssertEqual(assessment.verdict, .suspect)
        XCTAssertTrue(assessment.reasons.contains { $0.contains("0x00000000") })
    }

    func testOIDDecoding() {
        XCTAssertEqual(decodeOID(0x544D), "TM")
        XCTAssertEqual(decodeOID(0x2345), "#E")
    }

    func testSpeedClassDecoding() {
        XCTAssertEqual(decodeSpeedClass(4), "Class 10")
        XCTAssertEqual(decodeSpeedClass(0), "Class 0")
        XCTAssertNil(decodeSpeedClass(99))
    }
}
