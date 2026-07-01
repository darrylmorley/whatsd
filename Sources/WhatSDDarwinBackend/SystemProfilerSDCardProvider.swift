import Foundation
import WhatSDCore

/// Reads the built-in SD slot via `system_profiler -json SPCardReaderDataType`.
///
/// This is the fast, entitlement-free path for Phase 1. It only covers Apple's
/// built-in reader: USB card readers do not appear under SPCardReaderDataType
/// (they show up as generic USB storage), and the native IOKit + DiskArbitration
/// path that handles them is a later phase.
public struct SystemProfilerSDCardProvider: SDCardSnapshotProvider {
    public init() {}

    public func snapshot() throws -> [SDCard] {
        let data = try runSystemProfiler()
        return try parse(data)
    }

    // MARK: - Running system_profiler

    private func runSystemProfiler() throws -> Data {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["-json", "SPCardReaderDataType"]

        let output = Pipe()
        process.standardOutput = output
        // Discard stderr to /dev/null. A Pipe here would deadlock: we read stdout
        // to EOF before waitUntilExit, so a child that fills an unread stderr
        // pipe (~64 KB) would block forever.
        process.standardError = FileHandle.nullDevice

        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            throw SDCardError.systemProfilerFailed(status: process.terminationStatus)
        }
        return data
    }

    // MARK: - Parsing

    private func parse(_ data: Data) throws -> [SDCard] {
        let root: SPRoot
        do {
            root = try JSONDecoder().decode(SPRoot.self, from: data)
        } catch {
            throw SDCardError.parseFailed("\(error)")
        }

        var cards: [SDCard] = []
        for reader in root.readers {
            let readerInfo = SDCardReader(
                name: reader.name,
                vendorID: reader.vendorID,
                deviceID: reader.deviceID,
                linkSpeed: reader.linkSpeed,
                linkWidth: reader.linkWidth
            )
            for item in reader.items ?? [] {
                cards.append(card(from: item, reader: readerInfo))
            }
        }
        return cards
    }

    private func card(from item: SPCardItem, reader: SDCardReader) -> SDCard {
        SDCard(
            productName: item.productName,
            manufacturerID: parseHexInt(item.manufacturerID),
            oemID: item.oemID,
            serialNumber: item.serialNumber,
            manufactureDate: item.manufacturingDate,
            productRevision: item.productRevision,
            specVersion: item.specVersion,
            capacityInBytes: item.sizeInBytes,
            printedSpeedClass: parseSpeedClass(from: item.name),
            partitionMap: item.partitionMap,
            bsdName: item.bsdName,
            // SPCardReaderDataType is always Apple's built-in reader.
            connection: .builtIn,
            reader: reader,
            volumes: (item.volumes ?? []).map { volume in
                SDCardVolume(
                    name: volume.name,
                    fileSystem: volume.fileSystem,
                    sizeInBytes: volume.sizeInBytes,
                    freeSpaceInBytes: volume.freeSpaceInBytes,
                    mountPoint: volume.mountPoint,
                    writable: volume.writable.map { $0.lowercased() == "yes" }
                )
            }
        )
    }
}

// MARK: - Helpers

/// Parse a hex string like "0x22" into an Int.
func parseHexInt(_ value: String?) -> Int? {
    guard var string = value?.lowercased() else { return nil }
    if string.hasPrefix("0x") { string.removeFirst(2) }
    return Int(string, radix: 16)
}

/// Extract the speed class from a card name like "SDXC Card (Class 10)".
func parseSpeedClass(from name: String?) -> String? {
    guard
        let name,
        let open = name.firstIndex(of: "("),
        let close = name.firstIndex(of: ")"),
        open < close
    else { return nil }
    let inside = String(name[name.index(after: open)..<close])
    // Only accept a real speed-class group ("Class N"); ignore other
    // parenthesised text (e.g. a voltage) if the name format ever changes.
    return inside.hasPrefix("Class") ? inside : nil
}

// MARK: - JSON shape (private DTOs mirroring system_profiler output)

private struct SPRoot: Decodable {
    let readers: [SPReader]
    enum CodingKeys: String, CodingKey {
        case readers = "SPCardReaderDataType"
    }
}

private struct SPReader: Decodable {
    let name: String?
    let deviceID: String?
    let vendorID: String?
    let linkSpeed: String?
    let linkWidth: String?
    let items: [SPCardItem]?
    enum CodingKeys: String, CodingKey {
        case name = "_name"
        case deviceID = "spcardreader_device-id"
        case vendorID = "spcardreader_vendor-id"
        case linkSpeed = "spcardreader_link-speed"
        case linkWidth = "spcardreader_link-width"
        case items = "_items"
    }
}

private struct SPCardItem: Decodable {
    let name: String?
    let sizeInBytes: Int64?
    let partitionMap: String?
    let bsdName: String?
    let manufacturerID: String?
    let oemID: String?
    let manufacturingDate: String?
    let productName: String?
    let productRevision: String?
    let serialNumber: String?
    let specVersion: String?
    let volumes: [SPVolume]?
    enum CodingKeys: String, CodingKey {
        case name = "_name"
        case sizeInBytes = "size_in_bytes"
        case partitionMap = "partition_map_type"
        case bsdName = "bsd_name"
        case manufacturerID = "spcardreader_card_manufacturer-id"
        case oemID = "spcardreader_card_oemid"
        case manufacturingDate = "spcardreader_card_manufacturing_date"
        case productName = "spcardreader_card_productname"
        case productRevision = "spcardreader_card_productrevision"
        case serialNumber = "spcardreader_card_serialnumber"
        case specVersion = "spcardreader_card_specversion"
        case volumes
    }
}

private struct SPVolume: Decodable {
    let name: String?
    let fileSystem: String?
    let sizeInBytes: Int64?
    let freeSpaceInBytes: Int64?
    let mountPoint: String?
    let writable: String?
    enum CodingKeys: String, CodingKey {
        case name = "_name"
        case fileSystem = "file_system"
        case sizeInBytes = "size_in_bytes"
        case freeSpaceInBytes = "free_space_in_bytes"
        case mountPoint = "mount_point"
        case writable
    }
}
