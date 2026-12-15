import XCTest
@testable import WhatSDApp
@testable import WhatSDCore
@testable import WhatSDDarwinBackend

/// The Format Card window's model with a fake runner. No disk is touched;
/// candidates name "disk99".
@MainActor
final class FormatCardModelTests: XCTestCase {
    final class FakeRunner: EraseRunner, @unchecked Sendable {
        var commands: [EraseCommand] = []
        func run(_ command: EraseCommand) async -> EraseOutcome {
            commands.append(command)
            return EraseOutcome(exitStatus: 0, output: "Finished erase")
        }
    }

    nonisolated static let card = SDCard(productName: "SA16G", serialNumber: "0x1", capacityInBytes: 15_489_564_672,
                             bsdName: "disk99", connection: .builtIn,
                             volumes: [SDCardVolume(name: "NIKON D3200", sizeInBytes: 15_480_000_000,
                                                    freeSpaceInBytes: 12_690_000_000)])

    nonisolated static func safe(_ change: (inout FormatCandidate) -> Void = { _ in }) -> FormatCandidate {
        var c = FormatCandidate(bsdName: "disk99", isWholeDisk: true, isBuiltInSDSlotMedia: true,
                                holdsBootVolume: false, hasSystemContent: false, sizeInBytes: 15_489_564_672,
                                serialNumber: "0x1", volumeIDs: ["NIKON D3200"], volumeNames: ["NIKON D3200"],
                                writeProtected: false, mediaID: 7)
        change(&c)
        return c
    }

    func model(candidate: FormatCandidate? = safe(), fresh: FormatCandidate? = safe(), testRunning: Bool = false,
               runner: FakeRunner = FakeRunner(), formatted: @escaping (FormatFileSystem, String) -> Void = { _, _ in })
        -> FormatCardModel {
        let formatter = CardFormatter(readCandidate: { _ in fresh }, isTestRunning: { testRunning }, runner: runner)
        return FormatCardModel(card: Self.card, candidate: candidate, testRunning: testRunning,
                               formatter: formatter, onFormatted: formatted)
    }

    func testOfferedOnlyForTheBuiltInSlot() {
        XCTAssertTrue(FormatCardRouter.offers(Self.card))
        var usb = Self.card; usb.connection = .usb
        XCTAssertFalse(FormatCardRouter.offers(usb))
        var noDisk = Self.card; noDisk.bsdName = nil
        XCTAssertFalse(FormatCardRouter.offers(noDisk))
    }

    func testUnsafeDiskOpensRefused() {
        XCTAssertEqual(model(candidate: Self.safe { $0.isBuiltInSDSlotMedia = false }).phase, .refused([.notBuiltInSlot]))
        XCTAssertEqual(model(testRunning: true).phase, .refused([.testRunning]))
        XCTAssertEqual(model(candidate: nil).phase, .removed)
    }

    func testEraseNeedsTheTypedNameAndAValidName() {
        let m = model()
        XCTAssertEqual(m.phase, .ready)
        XCTAssertEqual(m.fileSystem, .fat32)
        XCTAssertFalse(m.canErase)
        m.typed = "nikon d3200"
        XCTAssertFalse(m.canErase)
        m.typed = "NIKON D3200"
        XCTAssertTrue(m.canErase)
        m.name = "WAY TOO LONG NAME"
        XCTAssertFalse(m.canErase)
    }

    func testEraseWithoutConfirmationRunsNothing() async {
        let runner = FakeRunner()
        let m = model(runner: runner)
        m.erase()
        XCTAssertEqual(m.phase, .ready)
        m.typed = "NIKON D3200"
        m.name = "BAD:NAME"
        m.erase()
        XCTAssertEqual(m.phase, .ready)
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(runner.commands.isEmpty)
    }

    func testConfirmedEraseFormatsAndReports() async {
        let runner = FakeRunner()
        var reported: (FormatFileSystem, String)?
        let m = model(runner: runner, formatted: { reported = ($0, $1) })
        m.typed = "NIKON D3200"
        m.name = "card"
        m.erase()
        for _ in 0..<50 where m.phase == .formatting { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(m.phase, .formatted(volumeName: "CARD"))
        XCTAssertEqual(runner.commands.map(\.arguments), [["eraseDisk", "MS-DOS FAT32", "CARD", "MBRFormat", "/dev/disk99"]])
        XCTAssertEqual(reported?.0, .fat32)
        XCTAssertEqual(reported?.1, "CARD")
    }

    func testCardSwappedAfterTheWindowOpenedIsNotErased() async {
        let runner = FakeRunner()
        let m = model(fresh: Self.safe { $0.serialNumber = "0x2" }, runner: runner)
        m.typed = "NIKON D3200"
        m.erase()
        for _ in 0..<50 where m.phase == .formatting { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertEqual(m.phase, .refused([.cardChanged]))
        XCTAssertTrue(runner.commands.isEmpty)
    }

    /// The window describes the card actually in the slot: a different card
    /// than the one clicked in the popover opens refused.
    func testDifferentCardThanTheOneClickedIsRefused() {
        var other = Self.card; other.serialNumber = "0x2"
        let formatter = CardFormatter(readCandidate: { _ in Self.safe() }, isTestRunning: { false }, runner: FakeRunner())
        let m = FormatCardModel(card: Self.card, clicked: other, candidate: Self.safe(), testRunning: false,
                                formatter: formatter)
        XCTAssertEqual(m.phase, .refused([.cardChanged]))
        let same = FormatCardModel(card: Self.card, clicked: Self.card, candidate: Self.safe(), testRunning: false,
                                   formatter: formatter)
        XCTAssertEqual(same.phase, .ready)
    }

    /// The card shown and the disk read come from separate reads: if their
    /// serials differ, the window opens refused.
    func testDiskReadFromADifferentCardIsRefused() {
        let formatter = CardFormatter(readCandidate: { _ in Self.safe() }, isTestRunning: { false }, runner: FakeRunner())
        let m = FormatCardModel(card: Self.card, clicked: Self.card, candidate: Self.safe { $0.serialNumber = "0x2" },
                                testRunning: false, formatter: formatter)
        XCTAssertEqual(m.phase, .refused([.cardChanged]))
    }

    /// An unbranded card with an all-zero serial opens ready, flagged so the
    /// window notes the blank serial.
    func testZeroSerialCardOpensWithAWarning() {
        var card = Self.card; card.serialNumber = "0x00000000"
        let formatter = CardFormatter(readCandidate: { _ in Self.safe { $0.serialNumber = "0x00000000" } },
                                      isTestRunning: { false }, runner: FakeRunner())
        let m = FormatCardModel(card: card, clicked: card, candidate: Self.safe { $0.serialNumber = "0x00000000" },
                                testRunning: false, formatter: formatter)
        XCTAssertEqual(m.phase, .ready)
        XCTAssertTrue(m.weakIdentity)
        XCTAssertFalse(model().weakIdentity)
    }
}
