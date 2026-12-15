import XCTest
@testable import WhatSDCore

/// Format Card's safety rules and command. Nothing here touches a disk: the
/// rules are pure and the command is only built, never run.
final class CardFormatTests: XCTestCase {
    /// A card in the built-in slot that passes every rule.
    static func safe(_ change: (inout FormatCandidate) -> Void = { _ in }) -> FormatCandidate {
        var c = FormatCandidate(bsdName: "disk99", isWholeDisk: true, isBuiltInSDSlotMedia: true,
                                holdsBootVolume: false, hasSystemContent: false, sizeInBytes: 15_489_564_672,
                                serialNumber: "0x9a3c51e7", volumeIDs: ["UUID-A"], volumeNames: ["NIKON D3200"],
                                writeProtected: false, mediaID: 0x1000a0369)
        change(&c)
        return c
    }

    // MARK: One test per rule

    func testOnlyTheBuiltInSlotsMedia() {
        XCTAssertNil(FormatSafety.builtInSlotRule(Self.safe()))
        XCTAssertEqual(FormatSafety.builtInSlotRule(Self.safe { $0.isBuiltInSDSlotMedia = false }), .notBuiltInSlot)
    }

    func testOnlyWholeDisks() {
        XCTAssertNil(FormatSafety.wholeDiskRule(Self.safe()))
        XCTAssertEqual(FormatSafety.wholeDiskRule(Self.safe { $0.isWholeDisk = false }), .notWholeDisk)
        XCTAssertEqual(FormatSafety.wholeDiskRule(Self.safe { $0.bsdName = "disk99s1" }), .notWholeDisk)
        XCTAssertEqual(FormatSafety.wholeDiskRule(Self.safe { $0.bsdName = "disk99; rm" }), .notWholeDisk)
        XCTAssertEqual(FormatSafety.wholeDiskRule(Self.safe { $0.bsdName = "" }), .notWholeDisk)
        XCTAssertEqual(FormatSafety.wholeDiskRule(Self.safe { $0.bsdName = "disk99\n" }), .notWholeDisk)
        XCTAssertEqual(FormatSafety.wholeDiskRule(Self.safe { $0.bsdName = "disk" }), .notWholeDisk)
    }

    func testNeverTheBootDisk() {
        XCTAssertNil(FormatSafety.notBootDiskRule(Self.safe()))
        XCTAssertEqual(FormatSafety.notBootDiskRule(Self.safe { $0.holdsBootVolume = true }), .bootDisk)
    }

    func testNeverADiskWithSystemContent() {
        XCTAssertNil(FormatSafety.noSystemContentRule(Self.safe()))
        XCTAssertEqual(FormatSafety.noSystemContentRule(Self.safe { $0.hasSystemContent = true }), .systemContent)
    }

    func testSizeLimitIsTwoTB() {
        XCTAssertNil(FormatSafety.sizeRule(Self.safe()))
        XCTAssertNil(FormatSafety.sizeRule(Self.safe { $0.sizeInBytes = FormatSafety.maxSize }))
        XCTAssertEqual(FormatSafety.sizeRule(Self.safe { $0.sizeInBytes = FormatSafety.maxSize + 1 }), .tooLarge)
        XCTAssertEqual(FormatSafety.sizeRule(Self.safe { $0.sizeInBytes = nil }), .unknownSize)
        XCTAssertEqual(FormatSafety.sizeRule(Self.safe { $0.sizeInBytes = 0 }), .unknownSize)
    }

    func testSerialIsNeededToProveIdentity() {
        XCTAssertNil(FormatSafety.serialRule(Self.safe()))
        XCTAssertEqual(FormatSafety.serialRule(Self.safe { $0.serialNumber = nil }), .noSerial)
        XCTAssertEqual(FormatSafety.serialRule(Self.safe { $0.serialNumber = "" }), .noSerial)
    }

    /// Unbranded cards often report an all-zero serial. They can be
    /// formatted (Darryl, 2026-12-04), with weaker swap protection; a serial
    /// that can't be read at all is still refused.
    func testAllZeroSerialIsAllowedButWeak() {
        for zero in ["0x0", "0x00000000", "0", "0X0000"] {
            XCTAssertNil(FormatSafety.serialRule(Self.safe { $0.serialNumber = zero }), zero)
            XCTAssertTrue(FormatSafety.hasWeakIdentity(Self.safe { $0.serialNumber = zero }), zero)
        }
        XCTAssertFalse(FormatSafety.hasWeakIdentity(Self.safe()))
        XCTAssertEqual(FormatSafety.serialRule(Self.safe { $0.serialNumber = nil }), .noSerial)
    }

    /// With an all-zero serial the re-check still needs the same disk, size,
    /// serial and volumes, and never accepts a card whose serial now reads
    /// differently.
    func testIdentityRecheckWithAZeroSerial() {
        let zero = Self.safe { $0.serialNumber = "0x0" }
        XCTAssertNil(FormatSafety.identityRule(original: zero, fresh: zero))
        for changed in [Self.safe { $0.serialNumber = "0x0"; $0.sizeInBytes = 31_000_000_000 },
                        Self.safe { $0.serialNumber = "0x0"; $0.volumeIDs = ["OTHER"] },
                        Self.safe { $0.serialNumber = "0x0"; $0.bsdName = "disk98" },
                        Self.safe { $0.serialNumber = nil },
                        Self.safe()] {
            XCTAssertEqual(FormatSafety.identityRule(original: zero, fresh: changed), .cardChanged, "\(changed)")
        }
        // A card with a real serial never matches one now reading zeros.
        XCTAssertEqual(FormatSafety.identityRule(original: Self.safe(), fresh: zero), .cardChanged)
    }

    /// A name starting with "-" could be read by diskutil as an option.
    func testNameCantStartWithADash() {
        XCTAssertEqual(VolumeNameRules.normalized("-x", for: .fat32).failureValue, .startsWithDash)
        XCTAssertEqual(VolumeNameRules.normalized("-x", for: .exfat).failureValue, .startsWithDash)
        XCTAssertEqual(try VolumeNameRules.normalized("a-b", for: .exfat).get(), "a-b")
    }

    func testLockedCardIsRefused() {
        XCTAssertNil(FormatSafety.writeProtectRule(Self.safe()))
        XCTAssertNil(FormatSafety.writeProtectRule(Self.safe { $0.writeProtected = nil }))
        XCTAssertEqual(FormatSafety.writeProtectRule(Self.safe { $0.writeProtected = true }), .writeProtected)
    }

    func testRunningTestBlocksFormatting() {
        XCTAssertNil(FormatSafety.noTestRunningRule(false))
        XCTAssertEqual(FormatSafety.noTestRunningRule(true), .testRunning)
    }

    func testIdentityRecheck() {
        let original = Self.safe()
        XCTAssertNil(FormatSafety.identityRule(original: original, fresh: Self.safe()))
        for changed in [Self.safe { $0.bsdName = "disk98" }, Self.safe { $0.sizeInBytes = 31_000_000_000 },
                        Self.safe { $0.serialNumber = "0x11111111" }, Self.safe { $0.serialNumber = nil },
                        Self.safe { $0.volumeIDs = ["UUID-B"] }, Self.safe { $0.volumeIDs = [] }] {
            XCTAssertEqual(FormatSafety.identityRule(original: original, fresh: changed), .cardChanged, "\(changed)")
        }
    }

    /// A card taken out and put back (or swapped for an identical one) gets a
    /// new disk object, so the re-check refuses it.
    func testReinsertedCardIsRefused() {
        let original = Self.safe()
        XCTAssertEqual(FormatSafety.identityRule(original: original, fresh: Self.safe { $0.mediaID = 0x1000a0400 }),
                       .cardChanged)
        XCTAssertEqual(FormatSafety.identityRule(original: original, fresh: Self.safe { $0.mediaID = nil }),
                       .cardChanged)
        XCTAssertEqual(FormatSafety.identityRule(original: Self.safe { $0.mediaID = nil }, fresh: Self.safe { $0.mediaID = nil }),
                       .cardChanged)
        let zero = Self.safe { $0.serialNumber = "0x00000000" }
        XCTAssertEqual(FormatSafety.identityRule(original: zero, fresh: Self.safe {
            $0.serialNumber = "0x00000000"; $0.mediaID = 0x1000a0400 }), .cardChanged)
    }

    func testSerialStates() {
        XCTAssertEqual(FormatSafety.serialState(nil), .missing)
        XCTAssertEqual(FormatSafety.serialState(""), .missing)
        XCTAssertEqual(FormatSafety.serialState("  "), .missing)
        XCTAssertEqual(FormatSafety.serialState("0x"), .blank)
        XCTAssertEqual(FormatSafety.serialState("0x00000000"), .blank)
        XCTAssertEqual(FormatSafety.serialState("0x00000000\n"), .blank)
        XCTAssertEqual(FormatSafety.serialState("\n"), .missing)
        XCTAssertEqual(FormatSafety.serialState("0x9a3c51e7"), .usable)
    }

    func testTypedConfirmation() throws {
        let target = try FormatSafety.validate(Self.safe(), testRunning: false).get()
        XCTAssertEqual(FormatSafety.confirmationWord(for: Self.safe()), "NIKON D3200")
        XCTAssertEqual(FormatSafety.confirmationWord(for: Self.safe { $0.volumeNames = [] }), "FORMAT")
        for wrong in ["", "nikon d3200", "NIKON D320", " NIKON D3200", "FORMAT"] {
            XCTAssertEqual(FormatSafety.confirm(target, typed: wrong, fileSystem: .fat32, name: "").failureValue,
                           .confirmationMismatch, wrong)
        }
        XCTAssertNotNil(try? FormatSafety.confirm(target, typed: "NIKON D3200", fileSystem: .fat32, name: "").get())
    }

    // MARK: The command only exists for a target that passed everything

    func testValidateRefusesEveryUnsafeCandidate() {
        let unsafe: [FormatCandidate] = [
            Self.safe { $0.isBuiltInSDSlotMedia = false }, Self.safe { $0.isWholeDisk = false },
            Self.safe { $0.holdsBootVolume = true }, Self.safe { $0.hasSystemContent = true },
            Self.safe { $0.sizeInBytes = FormatSafety.maxSize + 1 }, Self.safe { $0.serialNumber = nil },
            Self.safe { $0.writeProtected = true },
        ]
        for c in unsafe {
            XCTAssertNil(try? FormatSafety.validate(c, testRunning: false).get(), "\(c)")
        }
        XCTAssertNil(try? FormatSafety.validate(Self.safe(), testRunning: true).get())
        XCTAssertNotNil(try? FormatSafety.validate(Self.safe(), testRunning: false).get())
    }

    func testCommandNeedsAFreshCheckOfTheSameSafeCard() throws {
        let target = try FormatSafety.validate(Self.safe(), testRunning: false).get()
        let confirmed = try FormatSafety.confirm(target, typed: "NIKON D3200", fileSystem: .fat32, name: "card").get()

        XCTAssertNotNil(try? FormatSafety.command(for: confirmed, fresh: Self.safe(), testRunning: false).get())
        // Swapped card, a test started, or the disk now unsafe: no command.
        XCTAssertEqual(FormatSafety.command(for: confirmed, fresh: Self.safe { $0.serialNumber = "0x2" },
                                            testRunning: false).failureValue?.reasons, [.cardChanged])
        XCTAssertEqual(FormatSafety.command(for: confirmed, fresh: Self.safe(), testRunning: true).failureValue?.reasons,
                       [.testRunning])
        XCTAssertNil(try? FormatSafety.command(for: confirmed, fresh: Self.safe { $0.isBuiltInSDSlotMedia = false },
                                               testRunning: false).get())
        XCTAssertNil(try? FormatSafety.command(for: confirmed, fresh: Self.safe { $0.writeProtected = true },
                                               testRunning: false).get())
    }

    // MARK: The exact diskutil arguments

    func testFAT32Command() throws {
        let command = try Self.command(.fat32, name: "card")
        XCTAssertEqual(EraseCommand.executable, "/usr/sbin/diskutil")
        XCTAssertEqual(command.arguments, ["eraseDisk", "MS-DOS FAT32", "CARD", "MBRFormat", "/dev/disk99"])
    }

    func testExFATCommand() throws {
        let command = try Self.command(.exfat, name: "Holiday 24")
        XCTAssertEqual(command.arguments, ["eraseDisk", "ExFAT", "Holiday 24", "MBRFormat", "/dev/disk99"])
    }

    func testFAT16CommandAndDefaultNames() throws {
        XCTAssertEqual(try Self.command(.fat16, name: "", size: 1_967_128_576).arguments,
                       ["eraseDisk", "MS-DOS FAT16", "NO NAME", "MBRFormat", "/dev/disk99"])
        XCTAssertEqual(try Self.command(.exfat, name: "  ").arguments[2], "Untitled")
    }

    static func command(_ system: FormatFileSystem, name: String,
                        size: Int64 = 15_489_564_672) throws -> EraseCommand {
        let card = safe { $0.sizeInBytes = size }
        let target = try FormatSafety.validate(card, testRunning: false).get()
        let confirmed = try FormatSafety.confirm(target, typed: "NIKON D3200", fileSystem: system, name: name).get()
        return try FormatSafety.command(for: confirmed, fresh: card, testRunning: false).get()
    }

    /// The rules, not just the window's picker, refuse a file system the
    /// card's size doesn't allow (FAT16 on a 16 GB card).
    func testConfirmRefusesAFileSystemNotOfferedForTheSize() throws {
        let target = try FormatSafety.validate(Self.safe(), testRunning: false).get()
        XCTAssertEqual(FormatSafety.confirm(target, typed: "NIKON D3200", fileSystem: .fat16, name: "").failureValue,
                       .fileSystemNotForSize)
        for system in FormatFileSystem.choices(forCapacity: 15_489_564_672) {
            XCTAssertNotNil(try? FormatSafety.confirm(target, typed: "NIKON D3200", fileSystem: system, name: "").get())
        }
    }

    // MARK: Names and file systems

    func testFATNameRules() {
        XCTAssertEqual(try VolumeNameRules.normalized("card 1", for: .fat32).get(), "CARD 1")
        XCTAssertEqual(VolumeNameRules.normalized("TWELVE_CHARS", for: .fat32).failureValue, .tooLong(max: 11))
        XCTAssertEqual(VolumeNameRules.normalized("A/B", for: .fat32).failureValue, .invalidCharacters("/"))
        XCTAssertEqual(VolumeNameRules.normalized("Café", for: .fat32).failureValue, .invalidCharacters("é"))
        // Uppercasing must never change what was typed beyond case.
        XCTAssertEqual(VolumeNameRules.normalized("Straße", for: .fat32).failureValue, .invalidCharacters("ß"))
    }

    func testExFATNameRules() {
        XCTAssertEqual(try VolumeNameRules.normalized("Holiday 24", for: .exfat).get(), "Holiday 24")
        XCTAssertEqual(try VolumeNameRules.normalized("Café", for: .exfat).get(), "Café")
        XCTAssertEqual(VolumeNameRules.normalized("Twelve chars", for: .exfat).failureValue, .tooLong(max: 11))
        XCTAssertEqual(VolumeNameRules.normalized("a:b", for: .exfat).failureValue, .invalidCharacters(":"))
    }

    func testStandardFileSystemForEachSize() {
        XCTAssertEqual(FormatFileSystem.recommended(forCapacity: 1_967_128_576), .fat16)      // 2 GB SDSC
        XCTAssertEqual(FormatFileSystem.recommended(forCapacity: 15_489_564_672), .fat32)     // 16 GB SDHC
        XCTAssertEqual(FormatFileSystem.recommended(forCapacity: 31_914_983_424), .fat32)     // 32 GB SDHC
        XCTAssertEqual(FormatFileSystem.recommended(forCapacity: 63_864_569_856), .exfat)     // 64 GB SDXC
        XCTAssertEqual(FormatFileSystem.choices(forCapacity: 15_489_564_672), [.fat32, .exfat])
        XCTAssertEqual(FormatFileSystem.choices(forCapacity: 63_864_569_856), [.exfat, .fat32])
        XCTAssertNil(FormatFileSystem.warning(for: .fat32, capacity: 15_489_564_672))
        XCTAssertNotNil(FormatFileSystem.warning(for: .fat32, capacity: 63_864_569_856))
    }
}

extension Result {
    var failureValue: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
