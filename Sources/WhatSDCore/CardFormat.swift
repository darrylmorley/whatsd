import Foundation

// Format Card (free): the pure rules that decide whether a disk may be erased
// and the exact command that erases it. See planning/format-card.md.
//
// Safety by construction: the erase command (`EraseCommand`) can only be
// made by `FormatSafety.command(for:fresh:testRunning:)`, which needs a
// `ConfirmedErase`, which needs a `ValidatedTarget`, which only
// `FormatSafety.validate` makes after every rule passes. All three have
// fileprivate initialisers, so no other code (tests included) can make one
// from a raw device path.

// MARK: - File system

public enum FormatFileSystem: String, CaseIterable, Sendable {
    case fat16, fat32, exfat

    /// The `diskutil` personality name (`diskutil listFilesystems`).
    public var diskutilName: String {
        switch self {
        case .fat16: return "MS-DOS FAT16"
        case .fat32: return "MS-DOS FAT32"
        case .exfat: return "ExFAT"
        }
    }

    public var displayName: String {
        switch self {
        case .fat16: return "FAT16"
        case .fat32: return "FAT32"
        case .exfat: return "exFAT"
        }
    }

    static let twoGiB: Int64 = 2 * 1024 * 1024 * 1024
    static let thirtyTwoGiB: Int64 = 32 * 1024 * 1024 * 1024

    /// The SD standard's file system for a card of this size: FAT16 up to
    /// 2 GB (SDSC), FAT32 up to 32 GB (SDHC), exFAT above (SDXC).
    public static func recommended(forCapacity bytes: Int64) -> FormatFileSystem {
        if bytes <= twoGiB { return .fat16 }
        if bytes <= thirtyTwoGiB { return .fat32 }
        return .exfat
    }

    /// The choices offered, recommended first. FAT16 only fits small cards.
    public static func choices(forCapacity bytes: Int64) -> [FormatFileSystem] {
        if bytes <= twoGiB { return [.fat16, .fat32] }
        if bytes <= thirtyTwoGiB { return [.fat32, .exfat] }
        return [.exfat, .fat32]
    }

    /// A plain warning when this choice is not the standard's for the size.
    public static func warning(for system: FormatFileSystem, capacity bytes: Int64) -> String? {
        guard system != recommended(forCapacity: bytes) else { return nil }
        switch system {
        case .fat32 where bytes > thirtyTwoGiB:
            return "Cameras may not accept FAT32 on a card over 32 GB. Files over 4 GB can\u{2019}t be saved."
        case .exfat:
            return "Older cameras and devices may not read exFAT on a card this size."
        default:
            return "This isn\u{2019}t the standard format for a card this size."
        }
    }
}

// MARK: - Volume name

public enum VolumeNameError: Error, Hashable, Sendable {
    case tooLong(max: Int)
    case invalidCharacters(String)
    case startsWithDash

    public var message: String {
        switch self {
        case .tooLong(let max): return "Use \(max) characters or fewer."
        case .startsWithDash: return "The name can\u{2019}t start with \u{201C}-\u{201D}."
        case .invalidCharacters(let chars): return "Not allowed in the name: \u{201C}\(chars)\u{201D}"
        }
    }
}

public enum VolumeNameRules {
    public static let maxLength = 11

    /// FAT labels: DOS 8.3 file-name characters (`man newfs_msdos`), stored
    /// in capitals.
    static let fatAllowed = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 !#$%&'()-@^_`{}~")
    /// exFAT labels: any character except controls and these.
    static let exfatForbidden = CharacterSet(charactersIn: "\"*/:<>?\\|").union(.controlCharacters)

    public static func defaultName(for system: FormatFileSystem) -> String {
        system == .exfat ? "Untitled" : "NO NAME"
    }

    /// The name as it will be written, or why it can't be. Empty means the
    /// default name.
    public static func normalized(_ raw: String, for system: FormatFileSystem) -> Result<String, VolumeNameError> {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return .success(defaultName(for: system)) }
        // diskutil could read a leading "-" as an option.
        if trimmed.hasPrefix("-") { return .failure(.startsWithDash) }
        switch system {
        case .fat16, .fat32:
            // Check before uppercasing: "ß" would become "SS" and pass.
            let bad = trimmed.unicodeScalars.filter {
                !fatAllowed.contains($0) && !($0.isASCII && CharacterSet.lowercaseLetters.contains($0))
            }
            let upper = trimmed.uppercased()
            if !bad.isEmpty { return .failure(.invalidCharacters(String(String.UnicodeScalarView(bad)))) }
            if upper.count > maxLength { return .failure(.tooLong(max: maxLength)) }
            return .success(upper)
        case .exfat:
            let bad = trimmed.unicodeScalars.filter { exfatForbidden.contains($0) }
            if !bad.isEmpty { return .failure(.invalidCharacters(String(String.UnicodeScalarView(bad)))) }
            if trimmed.utf16.count > maxLength { return .failure(.tooLong(max: maxLength)) }
            return .success(trimmed)
        }
    }
}

// MARK: - Candidate and refusals

/// What the system says about one whole disk, read fresh each time.
public struct FormatCandidate: Equatable, Sendable {
    public var bsdName: String
    public var isWholeDisk: Bool
    /// The media under the Mac's built-in SD slot (`AppleSDXCSlot`), read
    /// from IOKit, not from a name or a location flag.
    public var isBuiltInSDSlotMedia: Bool
    /// A volume on this disk is mounted at "/" or under /System/Volumes.
    public var holdsBootVolume: Bool
    /// A macOS boot-support partition (ISC, Recovery, Apple Boot) is on this
    /// disk. Plain APFS or HFS+ data volumes don't count.
    public var hasSystemContent: Bool
    public var sizeInBytes: Int64?
    public var serialNumber: String?
    /// Volume UUIDs (or names when a UUID is missing), in disk order.
    public var volumeIDs: [String]
    public var volumeNames: [String]
    public var writeProtected: Bool?
    /// The IOKit registry ID of the card's disk (IOMedia). macOS creates a
    /// new disk object, with a new ID, each time a card is inserted, so this
    /// tells two insertions apart even for identical unbranded cards.
    public var mediaID: UInt64?

    public init(bsdName: String, isWholeDisk: Bool, isBuiltInSDSlotMedia: Bool, holdsBootVolume: Bool,
                hasSystemContent: Bool, sizeInBytes: Int64?, serialNumber: String?, volumeIDs: [String],
                volumeNames: [String], writeProtected: Bool?, mediaID: UInt64? = nil) {
        self.bsdName = bsdName
        self.isWholeDisk = isWholeDisk
        self.isBuiltInSDSlotMedia = isBuiltInSDSlotMedia
        self.holdsBootVolume = holdsBootVolume
        self.hasSystemContent = hasSystemContent
        self.sizeInBytes = sizeInBytes
        self.serialNumber = serialNumber
        self.volumeIDs = volumeIDs
        self.volumeNames = volumeNames
        self.writeProtected = writeProtected
        self.mediaID = mediaID
    }
}

public enum FormatRefusal: Error, Hashable, Sendable {
    case notBuiltInSlot, notWholeDisk, bootDisk, systemContent, unknownSize, tooLarge
    case noSerial, writeProtected, testRunning, cardChanged, confirmationMismatch, fileSystemNotForSize
    case invalidName(VolumeNameError)

    public var message: String {
        switch self {
        case .notBuiltInSlot: return "Only a card in the Mac\u{2019}s built-in SD slot can be formatted."
        case .notWholeDisk: return "WhatSD formats whole cards only."
        case .bootDisk: return "This disk holds macOS, so it can\u{2019}t be formatted."
        case .systemContent: return "This disk holds a Mac system volume, so it can\u{2019}t be formatted."
        case .unknownSize: return "The card\u{2019}s size couldn\u{2019}t be read."
        case .tooLarge: return "Cards over 2 TB can\u{2019}t be formatted yet."
        case .noSerial: return "The card\u{2019}s serial number couldn\u{2019}t be read, so WhatSD can\u{2019}t make sure it erases the right card."
        case .writeProtected: return "The card is locked. Slide the lock switch up, then try again."
        case .testRunning: return "A capacity or speed test is running. Wait for it to finish, or stop it."
        case .cardChanged: return "The card changed since this window opened. Close it and try again."
        case .confirmationMismatch: return "The name you typed doesn\u{2019}t match."
        case .fileSystemNotForSize: return "That format doesn\u{2019}t suit a card this size. Close this window and try again."
        case .invalidName(let error): return error.message
        }
    }
}

/// One or more refusals, as a `Result` failure.
public struct FormatRefusals: Error, Equatable, Sendable {
    public let reasons: [FormatRefusal]
}

// MARK: - Validated states (only FormatSafety can make these)

public struct ValidatedTarget: Equatable, Sendable {
    public let candidate: FormatCandidate
    fileprivate init(_ candidate: FormatCandidate) { self.candidate = candidate }
}

public struct ConfirmedErase: Equatable, Sendable {
    public let target: ValidatedTarget
    public let fileSystem: FormatFileSystem
    public let volumeName: String
    fileprivate init(target: ValidatedTarget, fileSystem: FormatFileSystem, volumeName: String) {
        self.target = target
        self.fileSystem = fileSystem
        self.volumeName = volumeName
    }
}

/// The one command that erases a card. Only made by `FormatSafety.command`.
public struct EraseCommand: Equatable, Sendable {
    public static let executable = "/usr/sbin/diskutil"
    public let bsdName: String
    public let arguments: [String]
    fileprivate init(_ confirmed: ConfirmedErase) {
        bsdName = confirmed.target.candidate.bsdName
        arguments = ["eraseDisk", confirmed.fileSystem.diskutilName, confirmed.volumeName,
                     "MBRFormat", "/dev/\(confirmed.target.candidate.bsdName)"]
    }
}

// MARK: - Rules

public enum FormatSafety {
    /// SDXC's largest size; SDUC cards are refused for now.
    public static let maxSize: Int64 = 2 * 1024 * 1024 * 1024 * 1024

    static func builtInSlotRule(_ c: FormatCandidate) -> FormatRefusal? {
        c.isBuiltInSDSlotMedia ? nil : .notBuiltInSlot
    }

    static func wholeDiskRule(_ c: FormatCandidate) -> FormatRefusal? {
        // A whole disk is "diskN" with no slice suffix, and IOKit says Whole.
        let digits = c.bsdName.dropFirst(4)
        let plain = c.bsdName.hasPrefix("disk") && !digits.isEmpty
            && digits.allSatisfy { $0.isASCII && $0.isNumber }
        return c.isWholeDisk && plain ? nil : .notWholeDisk
    }

    static func notBootDiskRule(_ c: FormatCandidate) -> FormatRefusal? {
        c.holdsBootVolume ? .bootDisk : nil
    }

    static func noSystemContentRule(_ c: FormatCandidate) -> FormatRefusal? {
        c.hasSystemContent ? .systemContent : nil
    }

    static func sizeRule(_ c: FormatCandidate) -> FormatRefusal? {
        guard let size = c.sizeInBytes, size > 0 else { return .unknownSize }
        return size > maxSize ? .tooLarge : nil
    }

    /// What a card's serial can prove: nothing (missing), not which card it
    /// is (blank, all zeros), or which card it is (usable).
    public enum SerialState: Equatable { case missing, blank, usable }

    public static func serialState(_ serial: String?) -> SerialState {
        guard var digits = serial?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !digits.isEmpty
        else { return .missing }
        if digits.hasPrefix("0x") { digits.removeFirst(2) }
        return digits.contains { $0 != "0" } ? .usable : .blank
    }

    /// The slot must have read the card's serial. An all-zero serial (common
    /// on unbranded cards) is allowed (Darryl, 2026-12-04); swaps are then
    /// caught by the disk object ID (`mediaID`) in `identityRule`.
    static func serialRule(_ c: FormatCandidate) -> FormatRefusal? {
        serialState(c.serialNumber) == .missing ? .noSerial : nil
    }

    /// True when the serial reads all zeros, so it can't tell this card from
    /// another unbranded one; the window notes it.
    public static func hasWeakIdentity(_ c: FormatCandidate) -> Bool {
        serialState(c.serialNumber) == .blank
    }

    static func writeProtectRule(_ c: FormatCandidate) -> FormatRefusal? {
        c.writeProtected == true ? .writeProtected : nil
    }

    static func noTestRunningRule(_ testRunning: Bool) -> FormatRefusal? {
        testRunning ? .testRunning : nil
    }

    /// The card now in the slot is the one the user confirmed: same disk,
    /// size, serial and volumes.
    static func identityRule(original: FormatCandidate, fresh: FormatCandidate) -> FormatRefusal? {
        let same = original.bsdName == fresh.bsdName
            && original.sizeInBytes == fresh.sizeInBytes
            && original.serialNumber == fresh.serialNumber
            && serialState(fresh.serialNumber) != .missing
            && original.volumeIDs == fresh.volumeIDs
            // Same disk object: a card taken out and put back, or swapped
            // for an identical one, gets a new one.
            && original.mediaID != nil && original.mediaID == fresh.mediaID
        return same ? nil : .cardChanged
    }

    /// Every reason this disk can't be formatted now; empty when it can.
    public static func refusals(for c: FormatCandidate, testRunning: Bool) -> [FormatRefusal] {
        [builtInSlotRule(c), wholeDiskRule(c), notBootDiskRule(c), noSystemContentRule(c),
         sizeRule(c), serialRule(c), writeProtectRule(c), noTestRunningRule(testRunning)]
            .compactMap { $0 }
    }

    public static func validate(_ c: FormatCandidate, testRunning: Bool) -> Result<ValidatedTarget, FormatRefusals> {
        let reasons = refusals(for: c, testRunning: testRunning)
        return reasons.isEmpty ? .success(ValidatedTarget(c)) : .failure(FormatRefusals(reasons: reasons))
    }

    /// What the user must type to confirm: the card's first volume name, or
    /// FORMAT when it has none.
    public static func confirmationWord(for c: FormatCandidate) -> String {
        c.volumeNames.first { !$0.isEmpty } ?? "FORMAT"
    }

    public static func confirm(_ target: ValidatedTarget, typed: String, fileSystem: FormatFileSystem,
                               name: String) -> Result<ConfirmedErase, FormatRefusal> {
        guard typed == confirmationWord(for: target.candidate) else { return .failure(.confirmationMismatch) }
        guard let size = target.candidate.sizeInBytes,
              FormatFileSystem.choices(forCapacity: size).contains(fileSystem)
        else { return .failure(.fileSystemNotForSize) }
        switch VolumeNameRules.normalized(name, for: fileSystem) {
        case .failure(let error): return .failure(.invalidName(error))
        case .success(let normalized):
            return .success(ConfirmedErase(target: target, fileSystem: fileSystem, volumeName: normalized))
        }
    }

    /// The erase command, only after the disk read again just now still
    /// passes every rule and is the same card that was confirmed.
    public static func command(for confirmed: ConfirmedErase, fresh: FormatCandidate,
                               testRunning: Bool) -> Result<EraseCommand, FormatRefusals> {
        var reasons = refusals(for: fresh, testRunning: testRunning)
        if let changed = identityRule(original: confirmed.target.candidate, fresh: fresh) { reasons.append(changed) }
        return reasons.isEmpty ? .success(EraseCommand(confirmed)) : .failure(FormatRefusals(reasons: reasons))
    }
}
