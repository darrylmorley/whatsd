import XCTest
@testable import WhatSDDarwinBackend
import WhatSDCore

/// Integration tests that exercise the REAL file IO (multi-file, F_NOCACHE /
/// F_FULLFSYNC, the write->verify barrier, cleanup) against a temp directory.
/// Fake detection itself is proven in the engine's unit tests; here we confirm
/// the real device round-trips a genuine "card" and cleans up.
final class CapacityIOTests: XCTestCase {
    private func makeTempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: dir)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testFileBackedDeviceRoundTripsGenuine() throws {
        let dir = try makeTempDir("whatsd-captest-device")
        // 8 MiB across 2 files (maxFileSize 4 MiB), 1 MiB chunks: exercises the
        // multi-file mapping and the write->read barrier.
        let device = FileBackedBlockDevice(directory: dir, advertisedCapacity: 8 << 20, maxFileSize: 4 << 20)
        defer { device.cleanup() }

        let result = try CapacityTester(salt: 0xCAFE)
            .run(device: device, config: .init(totalBytes: 8 << 20, chunkSize: 1 << 20))

        XCTAssertEqual(result.verdict, .genuine)
        XCTAssertEqual(result.verifiedBytes, 8 << 20)
        XCTAssertNil(result.firstFailureOffset)
    }

    func testRunnerCompletesAndCleansUp() throws {
        let volume = try makeTempDir("whatsd-fakevol")
        defer { try? FileManager.default.removeItem(at: volume) }

        var options = CapacityTestRunner.Options()
        options.chunkSize = 1 << 20
        options.maxFileSize = 4 << 20
        options.safetyMarginBytes = 0

        let result = try CapacityTestRunner().run(
            volumeMountPoint: volume.path,
            advertisedCapacity: 16 << 20,
            freeBytes: 8 << 20,
            options: options
        )

        XCTAssertEqual(result.verdict, .genuine)
        // The hidden test directory must be gone after the run.
        let testDir = volume.appendingPathComponent(".whatsd-captest")
        XCTAssertFalse(FileManager.default.fileExists(atPath: testDir.path))
    }

    func testCancellationStopsAndCleansUp() throws {
        let volume = try makeTempDir("whatsd-fakevol-cancel")
        defer { try? FileManager.default.removeItem(at: volume) }

        var options = CapacityTestRunner.Options()
        options.chunkSize = 1 << 20
        options.maxFileSize = 4 << 20
        options.safetyMarginBytes = 0

        var ticks = 0
        XCTAssertThrowsError(
            try CapacityTestRunner().run(
                volumeMountPoint: volume.path,
                advertisedCapacity: 64 << 20,
                freeBytes: 32 << 20,
                options: options,
                isCancelled: { ticks += 1; return ticks > 2 }
            )
        ) { error in
            XCTAssertEqual(error as? CapacityTestError, .cancelled)
        }
        // Even on cancel, cleanup must have removed the test directory.
        let testDir = volume.appendingPathComponent(".whatsd-captest")
        XCTAssertFalse(FileManager.default.fileExists(atPath: testDir.path))
    }

    func testInvalidOptionsThrowsNotCrashes() {
        var options = CapacityTestRunner.Options()
        options.chunkSize = 0   // would trap in a modulo without validation
        XCTAssertThrowsError(
            try CapacityTestRunner().run(
                volumeMountPoint: NSTemporaryDirectory(),
                advertisedCapacity: 1 << 20,
                freeBytes: 1 << 20,
                options: options
            )
        ) { error in
            XCTAssertEqual(error as? CapacityIOError, .invalidOptions)
        }
    }

    func testMisalignedReadThrows() throws {
        let dir = try makeTempDir("whatsd-misalign")
        let device = FileBackedBlockDevice(directory: dir, advertisedCapacity: 8 << 20, maxFileSize: 4 << 20)
        defer { device.cleanup() }
        // A read straddling the 4 MiB file boundary must throw, not span files.
        XCTAssertThrowsError(try device.read(count: 20, at: (4 << 20) - 10)) { error in
            XCTAssertEqual(error as? CapacityIOError, .misalignedAccess)
        }
    }
}
