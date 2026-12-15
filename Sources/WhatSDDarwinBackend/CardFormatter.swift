import Foundation
import IOKit
import DiskArbitration
import WhatSDCore

// Format Card (free): reading a disk's facts fresh from the system, and
// running the one erase command. The rules live in WhatSDCore
// (CardFormat.swift); this file only gathers facts and runs what the rules
// allow. See planning/format-card.md.

// MARK: - Reading a candidate

/// Facts about one partition (slice) of the disk.
struct FormatSlice: Equatable {
    var content: String?     // IOKit "Content", e.g. "DOS_FAT_32", "Apple_APFS"
    var volumeUUID: String?
    var volumeName: String?
}

/// Partition types that only a Mac's startup disk has (boot support and
/// recovery). Any of these refuses the disk. Plain APFS or HFS+ volumes are
/// not here: a card someone formatted on a Mac is still a card, and the
/// startup disk is refused anyway (not the SD slot, holds the boot volume).
let macSystemContent: Set<String> = [
    "Apple_APFS_ISC", "Apple_APFS_Recovery", "Apple_Boot",
    // GPT type GUIDs, as IOKit reports them on this Mac's own disk:
    "69646961-6700-11AA-AA11-00306543ECAC",   // APFS ISC (boot support)
    "52637672-7900-11AA-AA11-00306543ECAC",   // APFS Recovery
    "426F6F74-0000-11AA-AA11-00306543ECAC",   // Apple Boot
]

/// FAT volumes report an all-zero UUID; treat it as missing.
let zeroUUID = "00000000-0000-0000-0000-000000000000"

/// Partition names in disk order (s2 before s10).
func sortedSliceNames(_ names: [String]) -> [String] {
    func number(_ name: String) -> Int {
        Int(name.split(separator: "s").last.map(String.init) ?? "") ?? Int.max
    }
    return names.sorted { number($0) < number($1) }
}

/// Build a candidate from facts already read. Pure; unit-tested.
func makeFormatCandidate(bsdName: String, isWhole: Bool, slotWholeDisks: Set<String>, size: Int64?,
                         mountPoints: [String], slices: [FormatSlice], wholeContent: String?,
                         serial: String?, writeProtected: Bool?,
                         mediaIDBefore: UInt64? = nil, mediaIDAfter: UInt64? = nil) -> FormatCandidate {
    let boot = mountPoints.contains { $0 == "/" || $0.hasPrefix("/System/Volumes") }
    // A different disk object at the end of the read means the card changed
    // while it was being read: drop the ID and the serial so it's refused.
    let sameDisk = mediaIDBefore != nil && mediaIDBefore == mediaIDAfter
    let contents = slices.compactMap(\.content) + [wholeContent].compactMap { $0 }
    return FormatCandidate(
        bsdName: bsdName,
        isWholeDisk: isWhole,
        isBuiltInSDSlotMedia: slotWholeDisks.contains(bsdName),
        holdsBootVolume: boot,
        hasSystemContent: contents.contains { content in
            macSystemContent.contains { $0.caseInsensitiveCompare(content) == .orderedSame }
        },
        sizeInBytes: size,
        serialNumber: sameDisk ? serial : nil,
        volumeIDs: slices.map { slice in
            let uuid = slice.volumeUUID == zeroUUID ? nil : slice.volumeUUID
            return uuid ?? slice.volumeName ?? slice.content ?? "?"
        },
        volumeNames: slices.compactMap(\.volumeName),
        writeProtected: writeProtected,
        mediaID: sameDisk ? mediaIDBefore : nil
    )
}

/// Reads a fresh `FormatCandidate` for a whole disk from IOKit,
/// DiskArbitration and the mount table. Read only.
public struct FormatCandidateReader: Sendable {
    public init() {}

    public func candidate(bsdName: String) -> FormatCandidate? {
        let mediaIDBefore = mediaRegistryID(bsdName: bsdName)
        // The built-in slot's card, from AppleSDXCSlot: the only source of
        // "this is the SD slot's media" and of the CID serial.
        let slotCards = (try? IOKitSDCardProvider().snapshot()) ?? []
        let slotWholeDisks = Set(slotCards.compactMap(\.bsdName))
        let slotCard = slotCards.first { $0.bsdName == bsdName }

        guard let session = DASessionCreate(kCFAllocatorDefault),
              let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName),
              let description = DADiskCopyDescription(disk) as? [String: Any]
        else { return nil }

        let isWhole = boolValue(description[kDADiskDescriptionMediaWholeKey as String]) ?? false
        let size = intValue(description[kDADiskDescriptionMediaSizeKey as String]).map(Int64.init)
        let wholeContent = description[kDADiskDescriptionMediaContentKey as String] as? String
        let mountPoints = currentMountedVolumes()
            .filter { $0.wholeDisk == bsdName }
            .compactMap(\.volume.mountPoint)
        let slices = sliceNames(under: bsdName).map { slice(bsdName: $0, session: session) }

        // Read the slot again: if a different card arrived while the disk was
        // being read, its serial won't match and the serial is dropped, so
        // every rule that needs it refuses.
        let slotCardAfter = ((try? IOKitSDCardProvider().snapshot()) ?? []).first { $0.bsdName == bsdName }
        let serial = slotCardAfter?.serialNumber == slotCard?.serialNumber ? slotCard?.serialNumber : nil

        return makeFormatCandidate(
            bsdName: bsdName, isWhole: isWhole, slotWholeDisks: slotWholeDisks, size: size,
            mountPoints: mountPoints, slices: slices, wholeContent: wholeContent,
            serial: serial, writeProtected: slotCard?.writeProtectEnabled,
            mediaIDBefore: mediaIDBefore, mediaIDAfter: mediaRegistryID(bsdName: bsdName))
    }

    /// The IOKit registry ID of the whole disk's IOMedia object.
    private func mediaRegistryID(bsdName: String) -> UInt64? {
        guard let matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName) else { return nil }
        let media = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard media != 0 else { return nil }
        defer { IOObjectRelease(media) }
        var id: UInt64 = 0
        return IORegistryEntryGetRegistryEntryID(media, &id) == KERN_SUCCESS ? id : nil
    }

    /// The BSD names of the partitions under a whole disk, in order.
    private func sliceNames(under bsdName: String) -> [String] {
        guard let matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName) else { return [] }
        let media = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard media != 0 else { return [] }
        defer { IOObjectRelease(media) }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryCreateIterator(media, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                            &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var names: [String] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            if let name = registryString(entry, "BSD Name"), name != bsdName, name.hasPrefix(bsdName + "s") {
                names.append(name)
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return sortedSliceNames(names)
    }

    private func slice(bsdName: String, session: DASession) -> FormatSlice {
        guard let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName),
              let description = DADiskCopyDescription(disk) as? [String: Any]
        else { return FormatSlice() }
        var uuid: String?
        if let value = description[kDADiskDescriptionVolumeUUIDKey as String],
           CFGetTypeID(value as CFTypeRef) == CFUUIDGetTypeID() {
            uuid = CFUUIDCreateString(kCFAllocatorDefault, (value as! CFUUID)) as String?
        }
        return FormatSlice(
            content: description[kDADiskDescriptionMediaContentKey as String] as? String,
            volumeUUID: uuid,
            volumeName: description[kDADiskDescriptionVolumeNameKey as String] as? String)
    }
}

// MARK: - Running the erase

public struct EraseOutcome: Equatable, Sendable {
    public var exitStatus: Int32
    public var output: String
    public init(exitStatus: Int32, output: String) {
        self.exitStatus = exitStatus
        self.output = output
    }
}

/// Runs an erase. Takes only an `EraseCommand`, which can't be made from a
/// raw device path. Tests inject a fake; only `DiskutilEraseRunner` touches
/// a disk.
public protocol EraseRunner: Sendable {
    func run(_ command: EraseCommand) async -> EraseOutcome
}

/// The real runner: `/usr/sbin/diskutil` with the command's arguments.
public struct DiskutilEraseRunner: EraseRunner {
    public init() {}

    /// True inside an XCTest run. The real runner refuses there, so a test
    /// that picked it by mistake can never erase a disk.
    static var isRunningTests: Bool {
        NSClassFromString("XCTestCase") != nil
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    public func run(_ command: EraseCommand) async -> EraseOutcome {
        guard !Self.isRunningTests else {
            return EraseOutcome(exitStatus: -1, output: "The real erase never runs in tests.")
        }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: EraseCommand.executable)
                process.arguments = command.arguments
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    continuation.resume(returning: EraseOutcome(
                        exitStatus: process.terminationStatus, output: String(decoding: data, as: UTF8.self)))
                } catch {
                    continuation.resume(returning: EraseOutcome(exitStatus: -1, output: error.localizedDescription))
                }
            }
        }
    }
}

public enum FormatResult: Equatable, Sendable {
    case formatted(volumeName: String)
    case refused([FormatRefusal])
    case cardRemoved
    case failed(String)
}

/// Re-reads the card, rebuilds the command through the rules, and runs it.
/// Main actor: the re-check and the test-running check read app state; only
/// the erase itself runs off the main thread (inside the runner).
@MainActor
public struct CardFormatter {
    let readCandidate: @MainActor (String) -> FormatCandidate?
    let isTestRunning: @MainActor () -> Bool
    let runner: EraseRunner

    public init(readCandidate: @escaping @MainActor (String) -> FormatCandidate?,
                isTestRunning: @escaping @MainActor () -> Bool,
                runner: EraseRunner) {
        self.readCandidate = readCandidate
        self.isTestRunning = isTestRunning
        self.runner = runner
    }

    public func format(_ confirmed: ConfirmedErase) async -> FormatResult {
        let bsdName = confirmed.target.candidate.bsdName
        guard let fresh = readCandidate(bsdName) else { return .cardRemoved }
        let command: EraseCommand
        switch FormatSafety.command(for: confirmed, fresh: fresh, testRunning: isTestRunning()) {
        case .failure(let refusals): return .refused(refusals.reasons)
        case .success(let built): command = built
        }
        let outcome = await runner.run(command)
        if outcome.exitStatus == 0 { return .formatted(volumeName: confirmed.volumeName) }
        if readCandidate(bsdName) == nil { return .cardRemoved }
        return .failed(Self.lastLine(of: outcome.output))
    }

    /// diskutil's last non-empty line, which carries its error.
    nonisolated static func lastLine(of output: String) -> String {
        output.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces) ?? "diskutil failed with no message."
    }
}
