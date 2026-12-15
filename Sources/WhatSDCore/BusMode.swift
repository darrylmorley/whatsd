import Foundation

/// The bus mode the built-in slot is driving the card in, from IOKit's
/// "Speed Mode" string. Voltage plays no part: "Bus Voltage" is the card's
/// 3.3 V supply, not its signalling level.
public enum BusMode: Equatable, Sendable {
    case defaultSpeed, highSpeed, sdr12, sdr25, sdr50, ddr50, sdr104
    /// Shown exactly as macOS gives it, including UHS-II strings.
    case other(String)

    // Apple's plain-mode strings. Placeholders until a non-UHS card in the
    // built-in slot confirms the exact text (spec checkpoint 1, BLOCKERS.md).
    public static let appleHighSpeed = "High Speed"
    public static let appleDefaultSpeed = "Default Speed"

    public init?(apple: String?) {
        guard let raw = apple?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        switch raw {
        case "UHS: SDR12": self = .sdr12
        case "UHS: SDR25": self = .sdr25
        case "UHS: SDR50": self = .sdr50
        case "UHS: DDR50": self = .ddr50
        case "UHS: SDR104": self = .sdr104
        case Self.appleHighSpeed: self = .highSpeed
        case Self.appleDefaultSpeed: self = .defaultSpeed
        default: self = .other(raw)
        }
    }

    public var displayName: String {
        switch self {
        case .defaultSpeed: return "Default Speed"
        case .highSpeed: return "High Speed"
        case .sdr12: return "UHS-I SDR12"
        case .sdr25: return "UHS-I SDR25"
        case .sdr50: return "UHS-I SDR50"
        case .ddr50: return "UHS-I DDR50"
        case .sdr104: return "UHS-I SDR104"
        case .other(let raw): return raw
        }
    }

    /// The bus's top transfer speed in MB/s; nil for an unmapped mode.
    public var topSpeedMBps: Double? {
        switch self {
        case .defaultSpeed, .sdr12: return 12.5
        case .highSpeed, .sdr25: return 25
        case .sdr50, .ddr50: return 50
        case .sdr104: return 104
        case .other: return nil
        }
    }

    /// True for "UHS:" strings (mapped or not), false for the two plain
    /// modes, nil for anything else.
    public var isUHS: Bool? {
        switch self {
        case .defaultSpeed, .highSpeed: return false
        case .other(let raw): return raw.hasPrefix("UHS:") ? true : nil
        default: return true
        }
    }

    /// Raw "Highest Speed Mode" / "Card Speed Capabilities" values → the
    /// card's best mode. Entries need evidence from at least two cards (spec
    /// checkpoint 2). 3: SMI and Samsung GF8S5 cards, both running SDR104
    /// (11 Dec 2026). 2 has one card only (SA16G, SDR50), so it isn't mapped.
    public static let cardBestModeTable: [Int: BusMode] = [3: .sdr104]

    /// The "Card's best mode" row text, or nil when the value isn't mapped.
    public static func cardBestModeRow(
        for link: SDCardLink,
        table: [Int: BusMode] = cardBestModeTable
    ) -> String? {
        let best = link.highestSpeedMode.flatMap { table[$0] }
            ?? link.cardSpeedCapabilities.flatMap { table[$0] }
        guard let best else { return nil }
        if let bestSpeed = best.topSpeedMBps,
           let busSpeed = link.busMode?.topSpeedMBps,
           bestSpeed > busSpeed {
            return "\(best.displayName) (the slot limits it)"
        }
        return best.displayName
    }

    /// The note after a speed test when the read is at or above 90% of the
    /// bus top speed. Nil when the top speed is unknown.
    public static func slotLimitNote(readMBps: Double, topSpeedMBps: Double?) -> String? {
        guard let top = topSpeedMBps, top > 0, readMBps >= top * 0.9 else { return nil }
        return "Read speed is at the slot\u{2019}s limit (\(formatMBps(top)) MB/s); the card may be faster."
    }

    /// "50" or "12.5".
    public static func formatMBps(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }
}

/// The Bus section (built-in slot only), shared by the app and the CLI.
public struct BusSectionRows: Equatable {
    public var rows: [(label: String, value: String)]

    public init(rows: [(label: String, value: String)]) { self.rows = rows }

    public static func == (a: Self, b: Self) -> Bool {
        a.rows.map(\.label) == b.rows.map(\.label) && a.rows.map(\.value) == b.rows.map(\.value)
    }

    public static func make(for card: SDCard, bestModeTable: [Int: BusMode] = BusMode.cardBestModeTable) -> BusSectionRows? {
        guard card.connection == .builtIn, let link = card.link, let mode = link.busMode else { return nil }
        var rows: [(String, String)] = [("Bus mode", mode.displayName)]
        if let top = mode.topSpeedMBps { rows.append(("Bus top speed", "\(BusMode.formatMBps(top)) MB/s")) }
        if let best = BusMode.cardBestModeRow(for: link, table: bestModeTable) { rows.append(("Card\u{2019}s best mode", best)) }
        return BusSectionRows(rows: rows)
    }
}
