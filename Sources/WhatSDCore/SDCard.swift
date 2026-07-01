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
}

/// The negotiated electrical link between the reader and the card. Read
/// directly from IOKit (not benchmarked). The voltage is the key tell: UHS-I
/// requires 1.8V signaling, so a 3.3V link means the card is running plain
/// High Speed mode regardless of any printed UHS badge.
public struct SDCardLink: Sendable, Equatable, Codable {
    public var busVoltageMV: Int?
    public var baseFrequencyMHz: Int?
    public var busWidth: Int?
    public var highestSpeedMode: Int?
    public var hostSupportsUHSII: Bool?
    public var cardSupportsUHSII: Bool?

    public init(
        busVoltageMV: Int? = nil,
        baseFrequencyMHz: Int? = nil,
        busWidth: Int? = nil,
        highestSpeedMode: Int? = nil,
        hostSupportsUHSII: Bool? = nil,
        cardSupportsUHSII: Bool? = nil
    ) {
        self.busVoltageMV = busVoltageMV
        self.baseFrequencyMHz = baseFrequencyMHz
        self.busWidth = busWidth
        self.highestSpeedMode = highestSpeedMode
        self.hostSupportsUHSII = hostSupportsUHSII
        self.cardSupportsUHSII = cardSupportsUHSII
    }

    /// True when the link negotiated UHS-I signaling (1.8V). Uses a tolerance
    /// band around 1800 mV rather than `<= 1800`, so a spurious low reading is
    /// not mistaken for UHS (the only real SD signaling levels are 3.3V and 1.8V).
    public var isUHSActive: Bool? {
        busVoltageMV.map { (1700 ... 1950).contains($0) }
    }

    /// A plain-English summary of the negotiated ceiling, e.g.
    /// "High Speed (3.3V, 50 MHz, 4-bit), not UHS".
    public var summary: String? {
        guard let voltage = busVoltageMV else { return nil }
        var parts: [String] = []
        if let freq = baseFrequencyMHz { parts.append("\(freq) MHz") }
        if let width = busWidth { parts.append("\(width)-bit") }
        let mode = isUHSActive == true ? "UHS-I" : "High Speed"
        let detail = parts.isEmpty ? "" : " (\(parts.joined(separator: ", ")))"
        let uhs = isUHSActive == true ? "" : ", not UHS"
        return "\(mode)\(detail) at \(Double(voltage) / 1000) V\(uhs)"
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
