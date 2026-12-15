import XCTest

/// macOS gives the 26+ look (rounder popover corners, new glass) only to
/// binaries that record SDK 26 or later. SwiftPM's default build records the
/// deployment target instead, so Package.swift passes the SDK to the linker.
final class BuildSDKTests: XCTestCase {
    func testAppBinaryRecordsAModernSDK() throws {
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let app = products.appendingPathComponent("WhatSDApp")
        XCTAssertTrue(FileManager.default.fileExists(atPath: app.path), "no app binary at \(app.path)")

        let out = try Self.run("/usr/bin/otool", ["-l", app.path])
        let recorded = try XCTUnwrap(Self.recordedSDK(in: out), "no LC_BUILD_VERSION sdk line")
        XCTAssertGreaterThanOrEqual(Int(recorded.split(separator: ".")[0]) ?? 0, 26, "app binary records sdk \(recorded)")
    }

    /// The binary's minimum macOS must match the Info.plist minimum that
    /// smoke-test.sh writes (MIN_OS), or users on the lower version get a
    /// binary that runs but an app that won't open.
    func testBinaryMinimumMatchesTheInfoPlistMinimum() throws {
        let products = Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
        let out = try Self.run("/usr/bin/otool", ["-l", products.appendingPathComponent("WhatSDApp").path])
        let minos = try XCTUnwrap(Self.recordedField("minos", in: out), "no minos line")
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../scripts/smoke-test.sh").standardizedFileURL
        let text = try String(contentsOf: script, encoding: .utf8)
        let line = try XCTUnwrap(text.split(separator: "\n").first { $0.hasPrefix("MIN_OS=") }, "no MIN_OS in smoke-test.sh")
        let minOS = line.dropFirst("MIN_OS=".count).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        XCTAssertEqual(minos, minOS, "binary minos vs smoke-test.sh MIN_OS")
    }

    static func run(_ tool: String, _ args: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let errText = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw NSError(domain: "BuildSDKTests", code: Int(process.terminationStatus),
                          userInfo: [NSLocalizedDescriptionKey: "\(tool) failed: \(errText)"])
        }
        return String(decoding: data, as: UTF8.self)
    }

    static func recordedSDK(in otoolOutput: String) -> String? { recordedField("sdk", in: otoolOutput) }

    /// The value on the first "<field> N.N" line after LC_BUILD_VERSION.
    static func recordedField(_ field: String, in otoolOutput: String) -> String? {
        guard let start = otoolOutput.range(of: "LC_BUILD_VERSION") else { return nil }
        for line in otoolOutput[start.upperBound...].split(separator: "\n").prefix(8) {
            let parts = line.split(separator: " ")
            if parts.first.map(String.init) == field, parts.count > 1 { return String(parts[1]) }
        }
        return nil
    }
}
