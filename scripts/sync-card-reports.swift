#!/usr/bin/env swift
// Pulls closed `card-report` issues from the public repo and appends any new
// ones to data/card-reports.json as "needs-review" rows. Owner tool, run by
// hand: `swift scripts/sync-card-reports.swift`.
//
// Rules:
// - Append-only. Existing rows are never changed, so hand edits (brand, model,
//   verdict, status) survive a re-run. Deduplicated by issue number.
// - Issue text comes from anyone: only the pre-filled table is read, and a
//   report is skipped if the table is malformed or any value looks like a
//   serial number. Nothing from the free-text fields is copied.
// - New rows are "needs-review" and are ignored by the app until the owner
//   sets brand, model, verdict and `"status": "accepted"`. Then run
//   scripts/embed-card-reports.sh.
//
// The table parser is a copy of CardReportFields.parse in
// Sources/WhatSDCore/CardReport.swift (a script can't import the package).
// `--parse <file>` prints what it read, and CardReportSyncTests checks it
// against the Core parser.

import Foundation

let repo = "darrylmorley/whatsd"
let dataPath = "data/card-reports.json"

// MARK: - Table parser (copy of CardReportFields.parse)

let keys = [
    "Manufacturer ID", "OEM ID", "Product name", "Revision", "Manufacturer", "Advertised bytes",
    "Printed class", "Reader", "App version", "Write MB/s", "Read MB/s", "Sample bytes", "Capacity test",
]

func cells(_ inside: String) -> [String] {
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

func looksLikeSerial(_ value: String) -> Bool {
    let lower = value.lowercased()
    guard lower.hasPrefix("0x"), lower.count == 10 else { return false }
    return lower.dropFirst(2).allSatisfy { $0.isHexDigit }
}

/// The table's values by key, or nil if it fails any rule the Core parser has.
func parseTable(_ text: String) -> [String: String]? {
    var values: [String: String] = [:]
    for raw in text.components(separatedBy: .newlines) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard line.hasPrefix("|") else { continue }
        guard line.hasSuffix("|"), line.count >= 2 else { return nil }
        let parts = cells(String(line.dropFirst().dropLast()))
        guard parts.count == 2 else { return nil }
        if parts[0] == "Field" || parts[0].allSatisfy({ $0 == "-" || $0 == ":" }) { continue }
        guard keys.contains(parts[0]), values[parts[0]] == nil else { return nil }
        guard !looksLikeSerial(parts[1]) else { return nil }
        values[parts[0]] = parts[1]
    }
    guard let mid = values["Manufacturer ID"].flatMap({ Int($0) }), mid >= 0,
          let oid = values["OEM ID"], !oid.isEmpty, let pnm = values["Product name"], !pnm.isEmpty,
          let prv = values["Revision"], !prv.isEmpty,
          let reader = values["Reader"], ["builtIn", "usb", "unknown"].contains(reader) else { return nil }
    if let text = values["Advertised bytes"] {
        guard let value = Int64(text), value > 0 else { return nil }
    }
    let speed = [values["Write MB/s"], values["Read MB/s"], values["Sample bytes"]]
    if speed.contains(where: { $0 != nil }) {
        guard let w = speed[0].flatMap(Double.init), let r = speed[1].flatMap(Double.init),
              let s = speed[2].flatMap({ Int64($0) }), w.isFinite, r.isFinite, w >= 0, r >= 0, s > 0
        else { return nil }
    }
    if let text = values["Capacity test"], !["genuine", "fake", "none"].contains(text) { return nil }
    return values
}

// MARK: - Data file (mirrors CardReportsFile in Core)

struct Fingerprint: Codable { var mid: Int; var oid: String; var pnm: String; var prv: String }
struct Speed: Codable { var writeMBps: Double; var readMBps: Double; var sampleBytes: Int64 }
struct Row: Codable {
    var issue: Int?
    var status: String
    var fingerprint: Fingerprint
    var brand: String?
    var model: String?
    var advertisedBytes: Int64?
    var printedClass: String?
    var reader: String
    var speed: Speed?
    var capacityTest: String
    var verdict: String?
    var notes: String?
}
struct DataFile: Codable { var version: Int; var updated: String; var reports: [Row] }

func row(issue: Int, values: [String: String]) -> Row {
    var speed: Speed?
    if let w = values["Write MB/s"].flatMap(Double.init), let r = values["Read MB/s"].flatMap(Double.init),
       let s = values["Sample bytes"].flatMap({ Int64($0) }) {
        speed = Speed(writeMBps: w, readMBps: r, sampleBytes: s)
    }
    return Row(
        issue: issue, status: "needs-review",
        fingerprint: Fingerprint(mid: Int(values["Manufacturer ID"]!)!, oid: values["OEM ID"]!,
                                 pnm: values["Product name"]!, prv: values["Revision"]!),
        brand: nil, model: nil,
        advertisedBytes: values["Advertised bytes"].flatMap { Int64($0) },
        printedClass: values["Printed class"], reader: values["Reader"]!, speed: speed,
        capacityTest: values["Capacity test"] ?? "none", verdict: nil, notes: nil)
}

func sortedJSON(_ value: some Encodable) throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(value)
}

// MARK: - Main

let arguments = CommandLine.arguments
if arguments.count == 3, arguments[1] == "--parse" {
    // Test mode: print what the parser read, or "invalid".
    let text = (try? String(contentsOfFile: arguments[2], encoding: .utf8)) ?? ""
    if let values = parseTable(text) {
        print(String(decoding: try sortedJSON(values), as: UTF8.self))
    } else {
        print("invalid")
    }
    exit(0)
}

struct Issue: Decodable { var number: Int; var body: String }

let gh = Process()
gh.executableURL = URL(fileURLWithPath: "/usr/bin/env")
gh.arguments = ["gh", "issue", "list", "--repo", repo, "--label", "card-report", "--state", "closed",
                "--limit", "1000", "--json", "number,body"]
let output = Pipe()
gh.standardOutput = output
try gh.run()
let listing = output.fileHandleForReading.readDataToEndOfFile()
gh.waitUntilExit()
guard gh.terminationStatus == 0 else {
    FileHandle.standardError.write("gh failed; check `gh auth status`.\n".data(using: .utf8)!)
    exit(1)
}
let issues = try JSONDecoder().decode([Issue].self, from: listing)

var file = try JSONDecoder().decode(DataFile.self, from: Data(contentsOf: URL(fileURLWithPath: dataPath)))
let known = Set(file.reports.compactMap(\.issue))
var added = 0
for issue in issues.sorted(by: { $0.number < $1.number }) where !known.contains(issue.number) {
    guard let values = parseTable(issue.body) else {
        print("#\(issue.number): skipped, the report table is missing or malformed.")
        continue
    }
    file.reports.append(row(issue: issue.number, values: values))
    added += 1
    print("#\(issue.number): added as needs-review (\(values["Product name"]!)).")
}
if added > 0 {
    // The catalogue footer shows this date.
    let today = DateFormatter()
    today.locale = Locale(identifier: "en_US_POSIX")
    today.dateFormat = "yyyy-MM-dd"
    file.updated = today.string(from: Date())
    try sortedJSON(file).write(to: URL(fileURLWithPath: dataPath))
}
print("\(added) new report(s). Review them in \(dataPath), then run scripts/embed-card-reports.sh.")
