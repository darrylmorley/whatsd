import Foundation

/// Everything a card report may contain, and nothing else. Built from an
/// `SDCard` by copying named fields, so a serial, BSD name, volume name, mount
/// point, reader name or manufacture date can never reach a report: this type
/// has no field for them.
public struct CardReportFields: Equatable, Sendable {
    public var fingerprint: CardModelFingerprint
    public var manufacturer: String?
    public var advertisedBytes: Int64?
    public var printedClass: String?
    public var reader: CardReaderKind
    public var appVersion: String?
    public var speed: CardReportRow.Speed?
    public var capacityTest: CardReportRow.CapacityTest

    public init(
        fingerprint: CardModelFingerprint, manufacturer: String? = nil, advertisedBytes: Int64? = nil,
        printedClass: String? = nil, reader: CardReaderKind, appVersion: String? = nil,
        speed: CardReportRow.Speed? = nil, capacityTest: CardReportRow.CapacityTest = .none
    ) {
        self.fingerprint = fingerprint
        self.manufacturer = manufacturer
        self.advertisedBytes = advertisedBytes
        self.printedClass = printedClass
        self.reader = reader
        self.appVersion = appVersion
        self.speed = speed
        self.capacityTest = capacityTest
    }

    /// Nil when the card has no full fingerprint (it couldn't be catalogued).
    public init?(card: SDCard, appVersion: String?, speed: CardReportRow.Speed?,
                 capacityTest: CardReportRow.CapacityTest, savedGrades: PrintedGrades? = nil) {
        guard let fingerprint = CardModelFingerprint(card: card) else { return nil }
        let reader: CardReaderKind
        switch card.connection {
        case .builtIn: reader = .builtIn
        case .usb: reader = .usb
        case .unknown: reader = .unknown
        }
        self.init(
            fingerprint: fingerprint,
            manufacturer: ManufacturerRegistry.shared.name(for: fingerprint.mid),
            advertisedBytes: card.capacityInBytes,
            printedClass: Self.printedClass(card.printedSpeedClass, savedGrades),
            reader: reader,
            appVersion: appVersion,
            speed: speed,
            capacityTest: capacityTest
        )
    }

    /// macOS's speed class, then the user's ticked grades: "Class 10 U3 V30
    /// A2". Only grades the user saved; catalogue grades never go in a report.
    static func printedClass(_ macOS: String?, _ saved: PrintedGrades?) -> String? {
        let parts = [macOS, saved.flatMap { $0.isEmpty ? nil : $0.text }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    // Row keys, in table order. The sync script's parser uses the same list.
    enum Key: String, CaseIterable {
        case mid = "Manufacturer ID", oid = "OEM ID", pnm = "Product name", prv = "Revision"
        case manufacturer = "Manufacturer", advertised = "Advertised bytes", printedClass = "Printed class"
        case reader = "Reader", appVersion = "App version"
        case write = "Write MB/s", read = "Read MB/s", sample = "Sample bytes", capacity = "Capacity test"
    }

    var rows: [(Key, String)] {
        var rows: [(Key, String)] = [
            (.mid, String(fingerprint.mid)), (.oid, fingerprint.oid),
            (.pnm, fingerprint.pnm), (.prv, fingerprint.prv),
        ]
        if let manufacturer { rows.append((.manufacturer, manufacturer)) }
        if let advertisedBytes { rows.append((.advertised, String(advertisedBytes))) }
        if let printedClass { rows.append((.printedClass, printedClass)) }
        rows.append((.reader, reader.rawValue))
        if let appVersion { rows.append((.appVersion, appVersion)) }
        if let speed {
            rows.append((.write, String(speed.writeMBps)))
            rows.append((.read, String(speed.readMBps)))
            rows.append((.sample, String(speed.sampleBytes)))
        }
        if capacityTest != .none { rows.append((.capacity, capacityTest.rawValue)) }
        return rows
    }

    /// The report as a two-column markdown table, the format the sync script
    /// parses. Every value is sanitised: control characters removed, `\` and
    /// `|` escaped, so a value can't break the table.
    public var table: String {
        (["| Field | Value |", "|---|---|"] + rows.map { "| \($0.0.rawValue) | \(Self.escape($0.1)) |" })
            .joined(separator: "\n")
    }

    static func escape(_ value: String) -> String {
        String(String.UnicodeScalarView(value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "|", with: "\\|")
    }

    /// Splits a row's inside on unescaped `|`, undoing the escapes.
    static func cells(_ inside: String) -> [String] {
        var cells: [String] = []
        var current = ""
        var escaping = false
        for character in inside {
            if escaping { current.append(character); escaping = false; continue }
            if character == "\\" { escaping = true; continue }
            if character == "|" { cells.append(current); current = ""; continue }
            current.append(character)
        }
        cells.append(current)
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Looks like a 32-bit card serial ("0x" and 8 hex digits).
    static func looksLikeSerial(_ value: String) -> Bool {
        let lower = value.lowercased()
        guard lower.hasPrefix("0x"), lower.count == 10 else { return false }
        return lower.dropFirst(2).allSatisfy { $0.isHexDigit }
    }

    /// Parses a table made by `table`. Strict: nil for a wrong shape, an
    /// unknown, repeated or missing key, a bad number, or any value that looks
    /// like a serial number. Issue text comes from anyone, so it is untrusted.
    public static func parse(table: String) -> CardReportFields? {
        var values: [Key: String] = [:]
        for raw in table.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("|") else { continue }
            guard line.hasSuffix("|"), line.count >= 2 else { return nil }
            let parts = cells(String(line.dropFirst().dropLast()))
            guard parts.count == 2 else { return nil }
            if parts[0] == "Field" || parts[0].allSatisfy({ $0 == "-" || $0 == ":" }) { continue }
            guard let key = Key(rawValue: parts[0]), values[key] == nil else { return nil }
            guard !looksLikeSerial(parts[1]) else { return nil }
            values[key] = parts[1]
        }
        guard let midText = values[.mid], let mid = Int(midText), mid >= 0,
              let oid = values[.oid], !oid.isEmpty, let pnm = values[.pnm], !pnm.isEmpty,
              let prv = values[.prv], !prv.isEmpty,
              let readerText = values[.reader], let reader = CardReaderKind(rawValue: readerText) else { return nil }

        var advertised: Int64?
        if let text = values[.advertised] {
            guard let value = Int64(text), value > 0 else { return nil }
            advertised = value
        }
        var speed: CardReportRow.Speed?
        let speedTexts = [values[.write], values[.read], values[.sample]]
        if speedTexts.contains(where: { $0 != nil }) {
            guard let w = speedTexts[0].flatMap(Double.init), let r = speedTexts[1].flatMap(Double.init),
                  let s = speedTexts[2].flatMap({ Int64($0) }),
                  w.isFinite, r.isFinite, w >= 0, r >= 0, s > 0 else { return nil }
            speed = .init(writeMBps: w, readMBps: r, sampleBytes: s)
        }
        var capacity = CardReportRow.CapacityTest.none
        if let text = values[.capacity] {
            guard let value = CardReportRow.CapacityTest(rawValue: text) else { return nil }
            capacity = value
        }
        return CardReportFields(
            fingerprint: CardModelFingerprint(mid: mid, oid: oid, pnm: pnm, prv: prv),
            manufacturer: values[.manufacturer], advertisedBytes: advertised,
            printedClass: values[.printedClass], reader: reader, appVersion: values[.appVersion],
            speed: speed, capacityTest: capacity)
    }
}

/// The pre-filled GitHub issue for a report.
public enum CardReportLink {
    /// GitHub rejects very long URLs; stay well under.
    public static let maximumLength = 8000

    /// The new-issue URL. `shortened` is true when optional rows were dropped
    /// to fit; the fingerprint is never dropped.
    public static func url(for fields: CardReportFields, repo: String = AppIdentity.repo)
        -> (url: URL, shortened: Bool)
    {
        var current = fields
        var url = make(current, repo: repo)
        // Optional rows go first, least useful first; the fingerprint and
        // reader always stay.
        let drops: [(inout CardReportFields) -> Void] = [
            { $0.appVersion = nil }, { $0.manufacturer = nil }, { $0.printedClass = nil },
            { $0.speed = nil }, { $0.capacityTest = .none }, { $0.advertisedBytes = nil },
        ]
        var shortened = false
        for drop in drops where url.absoluteString.count > maximumLength {
            drop(&current)
            url = make(current, repo: repo)
            shortened = true
        }
        return (url, shortened)
    }

    /// Percent-encodes everything but unreserved characters, so `+`, `&` and
    /// `=` in a value can't be misread by GitHub.
    private static let unreserved = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func make(_ fields: CardReportFields, repo: String) -> URL {
        // The title isn't a table cell: only control characters are removed.
        let pnm = String(String.UnicodeScalarView(
            fields.fingerprint.pnm.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
        let title = "[Card Report] " + pnm
        let query = [
            ("template", "card-report.yml"), ("labels", "card-report"),
            ("title", title), ("report", fields.table),
        ].map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")"
        }.joined(separator: "&")
        return URL(string: "https://github.com/\(repo)/issues/new?\(query)")!
    }
}
