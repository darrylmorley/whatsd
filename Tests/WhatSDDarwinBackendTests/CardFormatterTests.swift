import XCTest
@testable import WhatSDDarwinBackend
@testable import WhatSDCore

/// The formatter with a fake runner. No test here runs diskutil or touches a
/// disk; every candidate names "disk99", which is not this Mac's card.
@MainActor
final class CardFormatterTests: XCTestCase {
    final class FakeRunner: EraseRunner, @unchecked Sendable {
        var commands: [EraseCommand] = []
        var outcome = EraseOutcome(exitStatus: 0, output: "Finished erase on disk99")
        func run(_ command: EraseCommand) async -> EraseOutcome {
            commands.append(command)
            return outcome
        }
    }

    final class Box<T>: @unchecked Sendable { var value: T; init(_ v: T) { value = v } }

    nonisolated static func safe(_ change: (inout FormatCandidate) -> Void = { _ in }) -> FormatCandidate {
        var c = FormatCandidate(bsdName: "disk99", isWholeDisk: true, isBuiltInSDSlotMedia: true,
                                holdsBootVolume: false, hasSystemContent: false, sizeInBytes: 15_489_564_672,
                                serialNumber: "0x9a3c51e7", volumeIDs: ["UUID-A"], volumeNames: ["CARD"],
                                writeProtected: false, mediaID: 7)
        change(&c)
        return c
    }

    nonisolated static func confirmed() throws -> ConfirmedErase {
        let target = try FormatSafety.validate(safe(), testRunning: false).get()
        return try FormatSafety.confirm(target, typed: "CARD", fileSystem: .fat32, name: "card").get()
    }

    func testFormatsTheSameSafeCard() async throws {
        let runner = FakeRunner()
        let formatter = CardFormatter(readCandidate: { _ in Self.safe() }, isTestRunning: { false }, runner: runner)
        let result = await formatter.format(try Self.confirmed())
        XCTAssertEqual(result, .formatted(volumeName: "CARD"))
        XCTAssertEqual(runner.commands.map(\.arguments),
                       [["eraseDisk", "MS-DOS FAT32", "CARD", "MBRFormat", "/dev/disk99"]])
    }

    func testSwappedCardIsNeverErased() async throws {
        let runner = FakeRunner()
        let formatter = CardFormatter(readCandidate: { _ in Self.safe { $0.serialNumber = "0x11111111" } },
                                      isTestRunning: { false }, runner: runner)
        let result = await formatter.format(try Self.confirmed())
        XCTAssertEqual(result, .refused([.cardChanged]))
        XCTAssertTrue(runner.commands.isEmpty)
    }

    func testRunningTestBlocksTheErase() async throws {
        let runner = FakeRunner()
        let formatter = CardFormatter(readCandidate: { _ in Self.safe() }, isTestRunning: { true }, runner: runner)
        let result = await formatter.format(try Self.confirmed())
        XCTAssertEqual(result, .refused([.testRunning]))
        XCTAssertTrue(runner.commands.isEmpty)
    }

    func testCardGoneBeforeTheEraseIsNeverErased() async throws {
        let runner = FakeRunner()
        let formatter = CardFormatter(readCandidate: { _ in nil }, isTestRunning: { false }, runner: runner)
        let result = await formatter.format(try Self.confirmed())
        XCTAssertEqual(result, .cardRemoved)
        XCTAssertTrue(runner.commands.isEmpty)
    }

    func testCardRemovedDuringTheErase() async throws {
        let runner = FakeRunner()
        runner.outcome = EraseOutcome(exitStatus: 1, output: "Error: -69825: Wiping volume data failed")
        let present = Box(true)
        let formatter = CardFormatter(readCandidate: { _ in
            defer { present.value = false }
            return present.value ? Self.safe() : nil
        }, isTestRunning: { false }, runner: runner)
        let result = await formatter.format(try Self.confirmed())
        XCTAssertEqual(result, .cardRemoved)
    }

    func testDiskutilErrorIsShown() async throws {
        let runner = FakeRunner()
        runner.outcome = EraseOutcome(exitStatus: 1, output: "Started erase on disk99\nError: -69877: Couldn't open device\n")
        let formatter = CardFormatter(readCandidate: { _ in Self.safe() }, isTestRunning: { false }, runner: runner)
        let result = await formatter.format(try Self.confirmed())
        XCTAssertEqual(result, .failed("Error: -69877: Couldn't open device"))
    }

    /// The real runner knows it is inside a test run and refuses there.
    func testRealRunnerKnowsItIsInATestRun() {
        XCTAssertTrue(DiskutilEraseRunner.isRunningTests)
    }

    // MARK: Candidate mapping

    nonisolated static func candidate(bsd: String = "disk99", whole: Bool = true, slot: Set<String> = ["disk99"],
                          mounts: [String] = ["/Volumes/CARD"],
                          slices: [FormatSlice] = [FormatSlice(content: "DOS_FAT_32", volumeUUID: "U1", volumeName: "CARD")],
                          wholeContent: String? = "FDisk_partition_scheme") -> FormatCandidate {
        makeFormatCandidate(bsdName: bsd, isWhole: whole, slotWholeDisks: slot, size: 15_489_564_672,
                            mountPoints: mounts, slices: slices, wholeContent: wholeContent,
                            serial: "0x1", writeProtected: false, mediaIDBefore: 7, mediaIDAfter: 7)
    }

    func testMappingOfASlotCard() {
        let c = Self.candidate()
        XCTAssertTrue(c.isBuiltInSDSlotMedia)
        XCTAssertFalse(c.holdsBootVolume)
        XCTAssertFalse(c.hasSystemContent)
        XCTAssertEqual(c.volumeIDs, ["U1"])
        XCTAssertEqual(c.volumeNames, ["CARD"])
        XCTAssertEqual(FormatSafety.refusals(for: c, testRunning: false), [])
    }

    func testMappingRefusesTheMacsOwnDisk() {
        let c = Self.candidate(bsd: "disk0", slot: ["disk99"], mounts: ["/", "/System/Volumes/Data"],
                               // disk0's real layout from the read-only probe: ISC, APFS, Recovery.
                               slices: [FormatSlice(content: "69646961-6700-11AA-AA11-00306543ECAC"),
                                        FormatSlice(content: "7C3457EF-0000-11AA-AA11-00306543ECAC"),
                                        FormatSlice(content: "52637672-7900-11AA-AA11-00306543ECAC")],
                               wholeContent: "GUID_partition_scheme")
        XCTAssertFalse(c.isBuiltInSDSlotMedia)
        XCTAssertTrue(c.holdsBootVolume)
        XCTAssertTrue(c.hasSystemContent)
        XCTAssertEqual(Set(FormatSafety.refusals(for: c, testRunning: false)),
                       [.notBuiltInSlot, .bootDisk, .systemContent])
    }

    func testMappingRefusesAnotherExternalDisk() {
        let c = Self.candidate(bsd: "disk10", slot: ["disk99"])
        XCTAssertEqual(FormatSafety.refusals(for: c, testRunning: false), [.notBuiltInSlot])
    }

    func testLastLineOfDiskutilOutput() {
        XCTAssertEqual(CardFormatter.lastLine(of: "a\nb\n\n"), "b")
        XCTAssertEqual(CardFormatter.lastLine(of: ""), "diskutil failed with no message.")
    }

    /// FAT volumes report an all-zero UUID; the name is a better identity.
    func testZeroVolumeUUIDFallsBackToTheName() {
        let c = Self.candidate(slices: [FormatSlice(content: "DOS_FAT_32",
                                                    volumeUUID: "00000000-0000-0000-0000-000000000000",
                                                    volumeName: "NIKON D3200")])
        XCTAssertEqual(c.volumeIDs, ["NIKON D3200"])
    }

    /// macOS boot-support partitions (as seen on this Mac's own disk in a
    /// read-only probe): ISC, Recovery, Apple Boot.
    func testAppleGPTTypesAreSystemContent() {
        for guid in ["69646961-6700-11AA-AA11-00306543ECAC", "52637672-7900-11aa-aa11-00306543ecac",
                     "426F6F74-0000-11AA-AA11-00306543ECAC", "Apple_APFS_ISC", "Apple_APFS_Recovery", "Apple_Boot"] {
            let c = Self.candidate(slices: [FormatSlice(content: guid, volumeUUID: nil, volumeName: nil)])
            XCTAssertTrue(c.hasSystemContent, guid)
        }
    }

    /// A card someone formatted as Mac OS Extended or APFS is still just a
    /// card: only boot-support partitions count as system content.
    func testMacFormattedCardIsNotSystemContent() {
        for content in ["Apple_HFS", "Apple_APFS", "7C3457EF-0000-11AA-AA11-00306543ECAC",
                        "48465300-0000-11AA-AA11-00306543ECAC"] {
            let c = Self.candidate(slices: [FormatSlice(content: content, volumeUUID: "U", volumeName: "MAC")])
            XCTAssertFalse(c.hasSystemContent, content)
        }
    }

    func testSlicesAreInDiskOrder() {
        XCTAssertEqual(sortedSliceNames(["disk4s10", "disk4s2", "disk4s1"]), ["disk4s1", "disk4s2", "disk4s10"])
    }

    /// If the disk object changed during the reader's own reads, the media ID
    /// and the serial are dropped, so the card is refused.
    func testDiskObjectChangedDuringTheReadIsRefused() {
        let c = makeFormatCandidate(bsdName: "disk99", isWhole: true, slotWholeDisks: ["disk99"], size: 1_000,
                                    mountPoints: [], slices: [], wholeContent: nil, serial: "0x1",
                                    writeProtected: false, mediaIDBefore: 7, mediaIDAfter: 8)
        XCTAssertNil(c.mediaID)
        XCTAssertNil(c.serialNumber)
        XCTAssertEqual(Self.candidate().mediaID, 7)
    }
}
