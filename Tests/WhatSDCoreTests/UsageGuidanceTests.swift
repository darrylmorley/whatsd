import XCTest
@testable import WhatSDCore

final class UsageGuidanceTests: XCTestCase {
    // Exact texts, so a wording change is a deliberate test change.
    let couldNotRead = "WhatSD couldn\u{2019}t read a speed class from the card. Check its label for the rating."
    let usbNoClass = "This reader doesn\u{2019}t show the card\u{2019}s speed class. If your Mac has an SD slot, use it to see it."
    let hint = "4K video needs U3 or V30. Cards don\u{2019}t report those badges, so check the label."
    let suspectWarning = "The card\u{2019}s identity looks faked, so its speed rating may be false."
    let exfat = "exFAT: no 4 GB file-size limit."
    let fat = "FAT: files over 4 GB can\u{2019}t be saved to it."
    let macOnly = "Formatted for Macs only. Most cameras can\u{2019}t use it, so format it in the camera first."
    let ntfsReadOnly = "NTFS: read-only on this Mac, and most cameras can\u{2019}t use it."
    let ntfsWritable = "NTFS: most cameras can\u{2019}t use it."
    let lock = "The lock switch is on, so nothing can be saved to the card."

    /// A built-in card whose identity assesses as genuine.
    func genuine(
        printed: String? = nil,
        volumes: [SDCardVolume] = [],
        lock: Bool? = nil,
        link: SDCardLink? = nil
    ) -> SDCard {
        SDCard(productName: "Extreme Pro", manufacturerID: 0x03, serialNumber: "0x1a3f9c04",
               printedSpeedClass: printed, connection: .builtIn, volumes: volumes,
               writeProtectEnabled: lock, link: link)
    }

    func texts(_ card: SDCard) -> [String] { usageGuidance(for: card).map(\.text) }

    // MARK: - Uses

    func testClassRows() {
        let cases: [(String, String, GuidanceLine.Tone)] = [
            ("Class 2", "Rated for photos and standard-definition video.", .info),
            ("Class 4", "Rated for photos and HD video.", .good),
            ("Class 6", "Rated for photos and HD video.", .good),
            ("Class 10", "Rated for photos and Full HD (1080p) video.", .good),
            ("U1", "Rated for photos and Full HD (1080p) video.", .good),
            ("V30", "Rated for photos and 4K video.", .good),
            ("V60", "Rated for photos, 4K and 8K video.", .good),
        ]
        for (printed, text, tone) in cases {
            let first = usageGuidance(for: genuine(printed: printed)).first
            XCTAssertEqual(first, GuidanceLine(tone: tone, text: text), printed)
        }
    }

    func testClassZeroIsCouldNotReadNotATableRow() {
        XCTAssertEqual(texts(genuine(printed: "Class 0")), [couldNotRead])
        XCTAssertEqual(texts(genuine(printed: " class0 ")), [couldNotRead])
    }

    func testClassZeroOnUSB() {
        XCTAssertEqual(texts(SDCard(printedSpeedClass: "Class 0", connection: .usb)), [usbNoClass])
    }

    func testNoClassByConnection() {
        XCTAssertEqual(texts(genuine()), [couldNotRead])
        XCTAssertEqual(texts(SDCard(connection: .usb)), [usbNoClass])
        XCTAssertEqual(texts(SDCard(connection: .unknown)), [couldNotRead])
    }

    func testUnparseableAndEmptyClass() {
        XCTAssertEqual(texts(genuine(printed: "Class 11")), [couldNotRead])
        XCTAssertEqual(texts(genuine(printed: "")), [couldNotRead])
    }

    func testAppClassesGiveNoUsesLineOrHint() {
        XCTAssertEqual(texts(genuine(printed: "A1")), [])
        XCTAssertEqual(texts(genuine(printed: "A2")), [])
    }

    // MARK: - Hint

    func testHintOnlyForBasicClassesBelow30() {
        XCTAssertEqual(texts(genuine(printed: "Class 10")).last, hint)
        XCTAssertEqual(texts(genuine(printed: "Class 2")).last, hint)
        for printed in ["U1", "U3", "V30", "A2"] {
            XCTAssertFalse(texts(genuine(printed: printed)).contains(hint), printed)
        }
    }

    // MARK: - Identity

    func testSuspectWarnsFirstAndDowngradesUses() {
        let card = SDCard(productName: "#EStora", manufacturerID: 0x22, serialNumber: "0x26262626",
                          printedSpeedClass: "Class 10", connection: .builtIn)
        XCTAssertEqual(usageGuidance(for: card), [
            GuidanceLine(tone: .caution, text: suspectWarning),
            GuidanceLine(tone: .info, text: "Rated for photos and Full HD (1080p) video if the card is genuine."),
            GuidanceLine(tone: .info, text: hint),
        ])
    }

    func testSuspectWithNoShownRatingGivesNoWarning() {
        for printed in [nil, "Class 0", "A2", "Class 11"] {
            let card = SDCard(productName: "#EStora", manufacturerID: 0x22, serialNumber: "0x26262626",
                              printedSpeedClass: printed, connection: .builtIn)
            XCTAssertFalse(texts(card).contains(suspectWarning), printed ?? "nil")
        }
    }

    func testFileSystemTones() {
        let tones = usageGuidance(for: genuine(volumes: [
            SDCardVolume(fileSystem: "exfat"), SDCardVolume(fileSystem: "msdos"),
            SDCardVolume(fileSystem: "apfs"), SDCardVolume(fileSystem: "ntfs"),
        ])).dropFirst().map(\.tone)
        XCTAssertEqual(tones, [.info, .info, .caution, .caution])
    }

    func testGenuineAndUnknownGiveNoWarning() {
        XCTAssertFalse(texts(genuine(printed: "Class 10")).contains(suspectWarning))
        XCTAssertFalse(texts(SDCard(connection: .usb)).contains(suspectWarning))
    }

    // MARK: - File system

    func fsLines(_ volumes: [SDCardVolume]) -> [String] {
        Array(texts(genuine(volumes: volumes)).dropFirst())   // drop the class line
    }

    func testFileSystemMatches() {
        let cases: [(String?, Bool?, [String])] = [
            ("exfat", nil, [exfat]),
            ("EXFAT", nil, [exfat]),
            ("ntfs", false, [ntfsReadOnly]),
            ("ntfs", true, [ntfsWritable]),
            ("ntfs", nil, [ntfsWritable]),
            ("ufsd_NTFS", true, [ntfsWritable]),
            ("apfs", nil, [macOnly]),
            ("hfs", nil, [macOnly]),
            ("Journaled HFS+", nil, [macOnly]),
            ("msdos", nil, [fat]),
            ("MS-DOS FAT32", nil, [fat]),
            ("zfs", nil, []),
            ("", nil, []),
            (nil, nil, []),
        ]
        for (name, writable, expected) in cases {
            XCTAssertEqual(fsLines([SDCardVolume(fileSystem: name, writable: writable)]), expected,
                           name ?? "nil")
        }
    }

    func testDuplicateKindsGiveOneLine() {
        XCTAssertEqual(fsLines([SDCardVolume(fileSystem: "msdos"), SDCardVolume(fileSystem: "MS-DOS FAT32")]), [fat])
    }

    func testMixedKindsInVolumeOrder() {
        XCTAssertEqual(fsLines([SDCardVolume(fileSystem: "msdos"), SDCardVolume(fileSystem: "exfat")]), [fat, exfat])
        XCTAssertEqual(fsLines([SDCardVolume(fileSystem: "exfat"), SDCardVolume(fileSystem: "msdos")]), [exfat, fat])
    }

    func testNoVolumes() {
        XCTAssertEqual(fsLines([]), [])
    }

    // MARK: - Lock

    func testLockSwitch() {
        XCTAssertEqual(texts(genuine(lock: true)), [couldNotRead, lock])
        XCTAssertEqual(texts(genuine(lock: false)), [couldNotRead])
        XCTAssertEqual(texts(genuine(lock: nil)), [couldNotRead])
    }

    // MARK: - Link

    func linkLine(_ link: SDCardLink, connection: ReaderConnection = .builtIn) -> String? {
        var card = genuine(link: link)
        card.connection = connection
        return texts(card).first { $0.hasPrefix("The card runs in") }
    }

    let highSpeedLine = "The card runs in High Speed mode here, so transfers can\u{2019}t go above about 25 MB/s."

    func testHighSpeedCeiling() {
        XCTAssertEqual(linkLine(SDCardLink(busVoltageMV: 3300, busWidth: 4, speedMode: BusMode.appleHighSpeed)),
                       highSpeedLine)
    }

    func testDefaultSpeedCeilingKeepsDecimal() {
        XCTAssertEqual(linkLine(SDCardLink(busWidth: 4, speedMode: BusMode.appleDefaultSpeed)),
                       "The card runs in Default Speed mode here, so transfers can\u{2019}t go above about 12.5 MB/s.")
    }

    func testUHSModesGiveNoLine() {
        for mode in ["UHS: SDR50", "UHS: SDR104", "UHS: SDR12"] {
            XCTAssertNil(linkLine(SDCardLink(busVoltageMV: 3300, baseFrequencyMHz: 50, busWidth: 4, speedMode: mode)), mode)
        }
    }

    func testMissingOrUnknownModeGivesNoLine() {
        XCTAssertNil(linkLine(SDCardLink(busVoltageMV: 3300, baseFrequencyMHz: 50, busWidth: 4)))
        XCTAssertNil(linkLine(SDCardLink(busVoltageMV: 3300, baseFrequencyMHz: 50, busWidth: 4, speedMode: "Weird")))
    }

    func testUSBCardWithLinkGivesNoLine() {
        XCTAssertNil(linkLine(SDCardLink(busWidth: 4, speedMode: BusMode.appleHighSpeed), connection: .usb))
    }

    // MARK: - Whole output

    func testFullOrder() {
        let card = SDCard(productName: "#EStora", manufacturerID: 0x22, serialNumber: "0x26262626",
                          printedSpeedClass: "Class 10", connection: .builtIn,
                          volumes: [SDCardVolume(fileSystem: "msdos"), SDCardVolume(fileSystem: "exfat")],
                          writeProtectEnabled: true,
                          link: SDCardLink(busVoltageMV: 3300, baseFrequencyMHz: 50, busWidth: 4,
                                           speedMode: BusMode.appleHighSpeed))
        XCTAssertEqual(texts(card), [
            suspectWarning,
            "Rated for photos and Full HD (1080p) video if the card is genuine.",
            hint,
            fat,
            exfat,
            lock,
            highSpeedLine,
        ])
    }

    func testEmptyCard() {
        XCTAssertEqual(texts(SDCard()), [couldNotRead])
    }
}
