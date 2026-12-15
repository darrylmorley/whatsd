import XCTest
@testable import WhatSDCore

/// The owner's sync script carries a copy of the Core table parser. These tests
/// run the script in `--parse` mode and check it reads exactly what Core does.
final class CardReportSyncTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func scriptParse(_ text: String) throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("card-\(UUID().uuidString).md")
        try text.write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["swift", repoRoot.appendingPathComponent("scripts/sync-card-reports.swift").path,
                             "--parse", file.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func coreValues(_ fields: CardReportFields) -> [String: String] {
        Dictionary(uniqueKeysWithValues: fields.rows.map { ($0.0.rawValue, $0.1) })
    }

    func testScriptAndCoreReadTheSameTables() throws {
        let full = CardReportFields(
            fingerprint: CardModelFingerprint(mid: 2, oid: "T|M", pnm: "SD`16\\G", prv: "3.0"),
            manufacturer: "Toshiba / Kioxia", advertisedBytes: 15_931_539_456, printedClass: "Class 10",
            reader: .builtIn, appVersion: "1.0.0",
            speed: .init(writeMBps: 21.4, readMBps: 23.9, sampleBytes: 1 << 30), capacityTest: .fake)
        let minimal = CardReportFields(fingerprint: CardModelFingerprint(mid: 34, oid: "#E", pnm: "#EStora", prv: "1.0"),
                                       reader: .usb)
        for fields in [full, minimal] {
            let output = try scriptParse("Intro text\n\n" + fields.table + "\n\nWhere | bought")
            let scriptValues = try JSONDecoder().decode([String: String].self, from: Data(output.utf8))
            XCTAssertEqual(scriptValues, coreValues(CardReportFields.parse(table: fields.table)!))
        }
    }

    func testScriptRejectsWhatCoreRejects() throws {
        let table = CardReportFields(fingerprint: CardModelFingerprint(mid: 2, oid: "TM", pnm: "SD16G", prv: "3.0"),
                                     reader: .builtIn).table
        let bad = [
            table + "\n| Serial number | 0x9a3c51e7 |",
            table.replacingOccurrences(of: "| SD16G |", with: "| 0x9A3C51E7 |"),
            table.replacingOccurrences(of: "| builtIn |", with: "| sideways |"),
            table.replacingOccurrences(of: "| 3.0 |", with: "| 3.0 | x |"),
            "no table here",
        ]
        for text in bad {
            XCTAssertNil(CardReportFields.parse(table: text))
            XCTAssertEqual(try scriptParse(text), "invalid", text)
        }
    }
}
