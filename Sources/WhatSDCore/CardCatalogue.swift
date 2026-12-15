import Foundation

// The card catalogue: what other people measured for each SD card model,
// built from reports the WhatSD developer has reviewed. See
// planning/card-catalogue.md. Pure and tested; the data ships inside the app
// (CardReportsData.swift: data/card-reports.json, base64-encoded).

/// A card model's identity: manufacturer ID, OEM ID, product name and
/// revision. The serial is never part of it.
public struct CardModelFingerprint: Codable, Hashable, Sendable {
    public var mid: Int
    public var oid: String
    public var pnm: String
    public var prv: String

    public init(mid: Int, oid: String, pnm: String, prv: String) {
        self.mid = mid
        self.oid = oid
        self.pnm = pnm
        self.prv = prv
    }

    /// Nil unless the card reports all four, each non-empty after trimming.
    /// Built from the card's own fields, never from `SDCard.modelFingerprint`
    /// (which turns a missing field into "" or "?").
    public init?(card: SDCard) {
        // Control characters are dropped, as the report table drops them, so
        // a reported fingerprint always equals the one used for lookup.
        func clean(_ value: String?) -> String? {
            guard let value else { return nil }
            let visible = String(String.UnicodeScalarView(
                value.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }))
            let trimmed = visible.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        guard let mid = card.manufacturerID,
              let oid = clean(card.oemID),
              let pnm = clean(card.productName),
              let prv = clean(card.productRevision) else { return nil }
        self.init(mid: mid, oid: oid, pnm: pnm, prv: prv)
    }
}

public enum CardReaderKind: String, Codable, Sendable {
    case builtIn, usb, unknown
}

/// One reviewed report, as stored in data/card-reports.json.
public struct CardReportRow: Codable, Equatable, Sendable {
    public enum Status: String, Codable, Sendable {
        case accepted
        case needsReview = "needs-review"
    }
    /// Only from a capacity test, never from the identity check alone.
    public enum CapacityTest: String, Codable, Sendable {
        case genuine, fake, none
    }
    /// The developer's call on this report.
    public enum Verdict: String, Codable, Sendable {
        case genuine, suspect, confirmedFake
    }
    public struct Speed: Codable, Equatable, Sendable {
        public var writeMBps: Double
        public var readMBps: Double
        public var sampleBytes: Int64
        public init(writeMBps: Double, readMBps: Double, sampleBytes: Int64) {
            self.writeMBps = writeMBps
            self.readMBps = readMBps
            self.sampleBytes = sampleBytes
        }
    }

    public var issue: Int?
    public var status: Status
    public var fingerprint: CardModelFingerprint
    public var brand: String?
    public var model: String?
    public var advertisedBytes: Int64?
    public var printedClass: String?
    public var reader: CardReaderKind
    public var speed: Speed?
    public var capacityTest: CapacityTest
    public var verdict: Verdict?
    public var notes: String?

    public init(
        issue: Int?, status: Status, fingerprint: CardModelFingerprint,
        brand: String? = nil, model: String? = nil, advertisedBytes: Int64? = nil,
        printedClass: String? = nil, reader: CardReaderKind, speed: Speed? = nil,
        capacityTest: CapacityTest = .none, verdict: Verdict? = nil, notes: String? = nil
    ) {
        self.issue = issue
        self.status = status
        self.fingerprint = fingerprint
        self.brand = brand
        self.model = model
        self.advertisedBytes = advertisedBytes
        self.printedClass = printedClass
        self.reader = reader
        self.speed = speed
        self.capacityTest = capacityTest
        self.verdict = verdict
        self.notes = notes
    }
}

public struct CardReportsFile: Codable, Equatable, Sendable {
    public var version: Int
    /// Set by hand or the sync script, never from the clock at build time.
    public var updated: String
    public var reports: [CardReportRow]

    public init(version: Int = 1, updated: String, reports: [CardReportRow]) {
        self.version = version
        self.updated = updated
        self.reports = reports
    }
}

/// Speed figures for one model from the reports that qualify.
public struct SpeedFigure: Equatable, Sendable {
    /// Qualifying values, sorted.
    public var values: [Double]
    public var count: Int { values.count }
    /// The median; with two values their mean. Nil below
    /// `CardCatalogue.minimumForTypical` values, so one or two readings are
    /// never presented as typical.
    public var typical: Double? {
        guard values.count >= CardCatalogue.minimumForTypical else { return nil }
        let middle = values.count / 2
        return values.count.isMultiple(of: 2) ? (values[middle - 1] + values[middle]) / 2 : values[middle]
    }

    public init(values: [Double]) { self.values = values.sorted() }
}

/// One model as the catalogue shows it.
public struct CatalogueModel: Equatable, Identifiable, Sendable {
    public enum Verdict: String, Equatable, Sendable {
        /// Only one report, or no verdicts: no badge.
        case unrated
        case genuine, suspect, confirmedFake
        /// Genuine and confirmed-fake reports both: fakes clone identities.
        case mixed
    }

    public var fingerprint: CardModelFingerprint
    public var brand: String?
    public var model: String?
    public var manufacturer: String?
    public var advertisedSizes: [Int64]
    public var printedClasses: [String]
    public var reportCount: Int
    public var write: SpeedFigure
    public var read: SpeedFigure
    public var verdict: Verdict
    /// Reports whose capacity test found fake capacity, or the developer
    /// confirmed fake.
    public var fakeReports: Int
    public var issues: [Int]
    /// U, V and A grades from the reports' "Printed class" text; nil when
    /// no report gives one.
    public var grades: CatalogueGrades? = nil

    public var id: CardModelFingerprint { fingerprint }
}

public struct CardCatalogue: Equatable, Sendable {
    /// Speed reports needed before a "typical" figure is shown.
    public static let minimumForTypical = 3
    /// Smaller speed samples flatter the card (its fast cache) and are left out.
    public static let minimumSampleBytes: Int64 = 256 << 20

    public var updated: String
    /// Sorted by report count, most first.
    public var models: [CatalogueModel]

    public init(updated: String, models: [CatalogueModel]) {
        self.updated = updated
        self.models = models
    }

    /// The catalogue shipped in this build.
    public static let shared = load(json: String(decoding: Data(base64Encoded: CardReportsData.base64) ?? Data(),
                                                  as: UTF8.self))

    static func decodeEmbedded() throws -> CardReportsFile {
        try JSONDecoder().decode(CardReportsFile.self, from: Data(base64Encoded: CardReportsData.base64) ?? Data())
    }

    /// Empty (never a crash) when the data is unreadable or a newer version.
    static func load(json: String) -> CardCatalogue {
        guard let file = try? JSONDecoder().decode(CardReportsFile.self, from: Data(json.utf8)),
              file.version == 1 else { return CardCatalogue(updated: "", models: []) }
        return build(from: file)
    }

    public static func build(from file: CardReportsFile) -> CardCatalogue {
        // Accepted rows with an issue number, one per issue (the first wins).
        var seenIssues: Set<Int> = []
        let rows = file.reports.filter { row in
            guard row.status == .accepted, let issue = row.issue else { return false }
            return seenIssues.insert(issue).inserted
        }
        // Group by fingerprint, keeping the order models first appear in.
        var order: [CardModelFingerprint] = []
        var groups: [CardModelFingerprint: [CardReportRow]] = [:]
        for row in rows {
            if groups[row.fingerprint] == nil { order.append(row.fingerprint) }
            groups[row.fingerprint, default: []].append(row)
        }
        let models = order.map { aggregate(groups[$0]!) }
        // Most reports first; ties keep first-appearance order (stable sort).
        let sorted = models.enumerated()
            .sorted { $0.element.reportCount != $1.element.reportCount
                ? $0.element.reportCount > $1.element.reportCount : $0.offset < $1.offset }
            .map(\.element)
        return CardCatalogue(updated: file.updated, models: sorted)
    }

    static func aggregate(_ rows: [CardReportRow]) -> CatalogueModel {
        let fingerprint = rows[0].fingerprint
        let speeds = rows.compactMap { row -> CardReportRow.Speed? in
            guard row.reader == .builtIn, let speed = row.speed,
                  speed.sampleBytes >= minimumSampleBytes else { return nil }
            return speed
        }
        let verdicts = rows.compactMap(\.verdict)
        let capacityFakes = rows.contains { $0.capacityTest == .fake }
        let verdict: CatalogueModel.Verdict
        if verdicts.contains(.confirmedFake) {
            verdict = verdicts.contains(.genuine) ? .mixed : .confirmedFake
        } else if capacityFakes {
            // A capacity test found fake capacity, without a developer verdict.
            verdict = verdicts.contains(.genuine) ? .mixed : .suspect
        } else if verdicts.contains(.suspect) {
            verdict = .suspect
        } else if verdicts.contains(.genuine), rows.count >= 2 {
            verdict = .genuine
        } else {
            verdict = .unrated
        }
        return CatalogueModel(
            fingerprint: fingerprint,
            brand: mostCommon(rows.map(\.brand)),
            model: mostCommon(rows.map(\.model)),
            manufacturer: ManufacturerRegistry.shared.name(for: fingerprint.mid),
            advertisedSizes: Array(Set(rows.compactMap(\.advertisedBytes))).sorted(),
            printedClasses: orderedUnique(rows.compactMap(\.printedClass)),
            reportCount: rows.count,
            write: SpeedFigure(values: speeds.map(\.writeMBps)),
            read: SpeedFigure(values: speeds.map(\.readMBps)),
            verdict: verdict,
            fakeReports: rows.filter { $0.capacityTest == .fake || $0.verdict == .confirmedFake }.count,
            issues: rows.compactMap(\.issue),
            grades: CatalogueGrades.from(printedClasses: rows.map(\.printedClass))
        )
    }

    /// The most common non-empty value; a tie goes to the one seen first.
    static func mostCommon(_ values: [String?]) -> String? {
        let present = values.compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        var counts: [String: Int] = [:]
        for value in present { counts[value, default: 0] += 1 }
        let top = counts.values.max() ?? 0
        return orderedUnique(present).first { counts[$0] == top }
    }

    static func orderedUnique(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        return values.filter { seen.insert($0).inserted }
    }

    public func model(for card: SDCard) -> CatalogueModel? {
        guard let fingerprint = CardModelFingerprint(card: card) else { return nil }
        return models.first { $0.fingerprint == fingerprint }
    }

    /// Case-insensitive match on brand, model, manufacturer or product name.
    /// An empty query returns everything.
    public func search(_ query: String) -> [CatalogueModel] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return models }
        return models.filter { model in
            [model.brand, model.model, model.manufacturer, model.fingerprint.pnm]
                .compactMap { $0 }
                .contains { $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}

/// The card panel's catalogue line, decided here so it can be tested.
public struct CatalogueLine: Equatable, Sendable {
    public enum Tone: Equatable, Sendable { case neutral, info, warning }
    public var text: String
    public var tone: Tone
    /// Whether "Report this card" is offered (needs a full identity).
    public var canReport: Bool
    /// The matched model, for opening the catalogue at it.
    public var model: CardModelFingerprint?

    public init(text: String, tone: Tone, canReport: Bool, model: CardModelFingerprint?) {
        self.text = text
        self.tone = tone
        self.canReport = canReport
        self.model = model
    }
}

extension CardCatalogue {
    public func line(for card: SDCard) -> CatalogueLine {
        guard let fingerprint = CardModelFingerprint(card: card) else {
            return CatalogueLine(
                text: "This card doesn\u{2019}t report a full identity, so it can\u{2019}t be matched to the catalogue.",
                tone: .neutral, canReport: false, model: nil)
        }
        guard let model = models.first(where: { $0.fingerprint == fingerprint }) else {
            return CatalogueLine(text: "Not in the catalogue yet.", tone: .neutral, canReport: true, model: nil)
        }
        func mbps(_ value: Double) -> String { String(format: "%.0f", value) }
        let reports = model.reportCount == 1 ? "1 report" : "\(model.reportCount) reports"
        var text: String
        if let typical = model.write.typical {
            text = "In the catalogue: typical write \(mbps(typical)) MB/s (\(reports))."
        } else if model.write.count == 1 {
            text = "In the catalogue: \(reports), write \(mbps(model.write.values[0])) MB/s."
        } else if model.write.count == 2 {
            text = "In the catalogue: \(reports), write \(mbps(model.write.values[0])) and \(mbps(model.write.values[1])) MB/s."
        } else {
            text = "In the catalogue: \(reports), no speed results yet."
        }
        var tone = CatalogueLine.Tone.info
        if model.fakeReports > 0 {
            text += " \(model.fakeReports) of \(model.reportCount) reports found fake capacity."
            tone = .warning
        }
        return CatalogueLine(text: text, tone: tone, canReport: true, model: fingerprint)
    }
}
