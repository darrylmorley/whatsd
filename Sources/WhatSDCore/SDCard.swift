import Foundation

/// How the card is connected to the Mac. This determines how much we can see:
/// the built-in slot exposes the card's identity registers; USB readers hide
/// them behind a generic disk bridge.
public enum ReaderConnection: String, Sendable, Codable {
    case builtIn
    case usb
    case unknown
}

/// The reader hardware the card sits in (not the card itself).
public struct SDCardReader: Sendable, Equatable, Codable {
    public var name: String?
    public var vendorID: String?
    public var deviceID: String?
    /// PCIe link of the built-in reader, e.g. "5.0 GT/s" or "Off" when idle.
    public var linkSpeed: String?
    public var linkWidth: String?

    public init(
        name: String? = nil,
        vendorID: String? = nil,
        deviceID: String? = nil,
        linkSpeed: String? = nil,
        linkWidth: String? = nil
    ) {
        self.name = name
        self.vendorID = vendorID
        self.deviceID = deviceID
        self.linkSpeed = linkSpeed
        self.linkWidth = linkWidth
    }
}

/// A mounted volume on the card.
public struct SDCardVolume: Sendable, Equatable, Codable {
    public var name: String?
    public var fileSystem: String?
    public var sizeInBytes: Int64?
    public var freeSpaceInBytes: Int64?
    public var mountPoint: String?
    public var writable: Bool?

    public init(
        name: String? = nil,
        fileSystem: String? = nil,
        sizeInBytes: Int64? = nil,
        freeSpaceInBytes: Int64? = nil,
        mountPoint: String? = nil,
        writable: Bool? = nil
    ) {
        self.name = name
        self.fileSystem = fileSystem
        self.sizeInBytes = sizeInBytes
        self.freeSpaceInBytes = freeSpaceInBytes
        self.mountPoint = mountPoint
        self.writable = writable
    }

    /// The share of the volume in use, 0...1, or nil when the size or free
    /// space is unknown (or the size is zero).
    public var usedFraction: Double? {
        guard let size = sizeInBytes, let free = freeSpaceInBytes, size > 0 else { return nil }
        return min(max(Double(size - free) / Double(size), 0), 1)
    }
}

/// The negotiated link between the built-in reader and the card, read
/// directly from IOKit (not benchmarked). The bus mode comes from Apple's
/// "Speed Mode" string. "Bus Voltage" is the card's 3.3 V supply, not its
/// signalling level, so it is stored but decides nothing.
public struct SDCardLink: Sendable, Equatable, Codable {
    public var busVoltageMV: Int?
    public var baseFrequencyMHz: Int?
    public var busWidth: Int?
    public var highestSpeedMode: Int?
    public var hostSupportsUHSII: Bool?
    public var cardSupportsUHSII: Bool?
    public var speedMode: String?
    public var clockMHz: Int?
    public var cardSpeedCapabilities: Int?

    public init(
        busVoltageMV: Int? = nil,
        baseFrequencyMHz: Int? = nil,
        busWidth: Int? = nil,
        highestSpeedMode: Int? = nil,
        hostSupportsUHSII: Bool? = nil,
        cardSupportsUHSII: Bool? = nil,
        speedMode: String? = nil,
        clockMHz: Int? = nil,
        cardSpeedCapabilities: Int? = nil
    ) {
        self.busVoltageMV = busVoltageMV
        self.baseFrequencyMHz = baseFrequencyMHz
        self.busWidth = busWidth
        self.highestSpeedMode = highestSpeedMode
        self.hostSupportsUHSII = hostSupportsUHSII
        self.cardSupportsUHSII = cardSupportsUHSII
        self.speedMode = speedMode
        self.clockMHz = clockMHz
        self.cardSpeedCapabilities = cardSpeedCapabilities
    }

    public var busMode: BusMode? { BusMode(apple: speedMode) }

    /// Calculated Clock Frequency (MHz), or Base Frequency when that's missing.
    public var displayClockMHz: Int? { clockMHz ?? baseFrequencyMHz }

    /// Link summaries saved before the bus-mode change ("… at 3.3 V, not UHS").
    public static func isLegacySummary(_ text: String) -> Bool {
        text.range(of: #" at [0-9.]+ V"#, options: .regularExpression) != nil
    }

    /// True when Apple's mode is a UHS one, false for High Speed and Default
    /// Speed, nil when the mode is missing or unrecognised.
    public var isUHSActive: Bool? { busMode?.isUHS }

    /// The Link row, e.g. "UHS-I SDR50, 100 MHz, 4-bit". Without a mode it
    /// shows whichever of clock and width are known; nil when none are.
    public var summary: String? {
        var parts: [String] = []
        if let mode = busMode { parts.append(mode.displayName) }
        if let clock = displayClockMHz { parts.append("\(clock) MHz") }
        if let width = busWidth { parts.append("\(width)-bit") }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// Everything we know about a single inserted SD card.
///
/// Tier 1 (read from the card's CID/CSD registers) is the identity. The serial
/// number is per-physical-card and is treated as local-only: it powers the
/// counterfeit heuristic but must never be uploaded to the shared database.
public struct SDCard: Sendable, Equatable, Codable {
    // Tier 1: identity
    public var productName: String?
    public var manufacturerID: Int?       // MID, decoded from hex
    public var manufacturerName: String?  // resolved from the MID registry
    public var oemID: String?             // OID
    public var serialNumber: String?      // raw; LOCAL ONLY, never uploaded
    public var manufactureDate: String?   // e.g. "2024-06"
    public var productRevision: String?
    public var specVersion: String?
    public var capacityInBytes: Int64?
    /// Speed class as macOS reports it, e.g. "Class 10". Note: macOS does NOT
    /// expose UHS / Video / App classes; those require a real benchmark.
    public var printedSpeedClass: String?
    public var partitionMap: String?
    public var bsdName: String?

    public var connection: ReaderConnection
    public var reader: SDCardReader?
    public var volumes: [SDCardVolume]

    // Rich fields, available via the IOKit backend only.
    public var cardType: String?          // "SDHC" / "SDXC"
    public var applicationID: Int?        // raw OID integer (oemID is its ASCII decode)
    public var writeProtectEnabled: Bool? // the physical lock switch
    public var blockCount: Int?           // 512-byte sectors
    public var link: SDCardLink?

    public init(
        productName: String? = nil,
        manufacturerID: Int? = nil,
        manufacturerName: String? = nil,
        oemID: String? = nil,
        serialNumber: String? = nil,
        manufactureDate: String? = nil,
        productRevision: String? = nil,
        specVersion: String? = nil,
        capacityInBytes: Int64? = nil,
        printedSpeedClass: String? = nil,
        partitionMap: String? = nil,
        bsdName: String? = nil,
        connection: ReaderConnection = .unknown,
        reader: SDCardReader? = nil,
        volumes: [SDCardVolume] = [],
        cardType: String? = nil,
        applicationID: Int? = nil,
        writeProtectEnabled: Bool? = nil,
        blockCount: Int? = nil,
        link: SDCardLink? = nil
    ) {
        self.productName = productName
        self.manufacturerID = manufacturerID
        // Auto-resolve the human manufacturer name from the MID if not supplied.
        self.manufacturerName = manufacturerName
            ?? manufacturerID.flatMap { ManufacturerRegistry.shared.name(for: $0) }
        self.oemID = oemID
        self.serialNumber = serialNumber
        self.manufactureDate = manufactureDate
        self.productRevision = productRevision
        self.specVersion = specVersion
        self.capacityInBytes = capacityInBytes
        self.printedSpeedClass = printedSpeedClass
        self.partitionMap = partitionMap
        self.bsdName = bsdName
        self.connection = connection
        self.reader = reader
        self.volumes = volumes
        self.cardType = cardType
        self.applicationID = applicationID
        self.writeProtectEnabled = writeProtectEnabled
        self.blockCount = blockCount
        self.link = link
    }

    /// The model-level fingerprint used to dedup cards in the shared database.
    /// Deliberately excludes the serial number (which is per-physical-card and
    /// quasi-identifying).
    public var modelFingerprint: String {
        let mid = manufacturerID.map(String.init) ?? "?"
        // Escape ":" and "\" in each field so a value containing the delimiter
        // cannot collide with a different field layout.
        return [mid, oemID ?? "", productName ?? "", productRevision ?? ""]
            .map { $0.replacingOccurrences(of: "\\", with: "\\\\")
                     .replacingOccurrences(of: ":", with: "\\:") }
            .joined(separator: ":")
    }

    /// Human manufacturer string with the hex MID, e.g. "Toshiba / Kioxia (0x2)"
    /// or "0x22 (unrecognised)". Shared by the CLI and the app.
    public var manufacturerDisplay: String? {
        guard let mid = manufacturerID else { return manufacturerName }
        let hex = "0x\(String(mid, radix: 16))"
        return manufacturerName.map { "\($0) (\(hex))" } ?? "\(hex) (unrecognised)"
    }
}

extension SDCard: Identifiable {
    /// A stable identity for SwiftUI lists: the whole-disk BSD name when known,
    /// otherwise the connection + model fingerprint. Avoids array-index identity.
    public var id: String { bsdName ?? "\(connection.rawValue):\(modelFingerprint)" }
}

extension SDCardVolume: Identifiable {
    public var id: String { mountPoint ?? name ?? "volume" }
}
