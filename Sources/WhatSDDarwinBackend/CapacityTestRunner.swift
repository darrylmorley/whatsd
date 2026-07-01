import Foundation
import WhatSDCore

/// Runs the capacity test against a real card's free space end to end: sizes the
/// test (free space minus a safety margin), creates a hidden test directory on
/// the card, drives the tester with a fresh random salt, and always cleans up.
///
/// Synchronous and cancellable/observable via closures; the UI runs it on a
/// background task.
public struct CapacityTestRunner {
    public struct Options: Sendable {
        public var chunkSize: Int = 4 << 20
        /// Per-file cap. Must be a multiple of chunkSize, and stays under FAT32's
        /// 4 GiB file-size limit. 1 GiB satisfies both.
        public var maxFileSize: Int64 = 1 << 30
        public var safetyMarginBytes: Int64 = 64 << 20
        public init() {}
    }

    public init() {}

    public func run(
        volumeMountPoint: String,
        advertisedCapacity: Int64,
        freeBytes: Int64,
        options: Options = Options(),
        isCancelled: () -> Bool = { false },
        onProgress: (CapacityProgress) -> Void = { _ in }
    ) throws -> CapacityTestResult {
        // Validate public options as a thrown error, not a precondition trap
        // (a trap would crash and bypass cleanup).
        guard options.chunkSize > 0,
              options.maxFileSize > 0,
              options.maxFileSize % Int64(options.chunkSize) == 0
        else {
            throw CapacityIOError.invalidOptions
        }

        // Leave headroom so we never 100%-fill the filesystem.
        let margin = max(options.safetyMarginBytes, freeBytes / 100)
        let total = max(0, freeBytes - margin)

        let directory = URL(fileURLWithPath: volumeMountPoint).appendingPathComponent(".whatsd-captest")
        // Clear any leftovers from a previous interrupted run, then recreate.
        try? FileManager.default.removeItem(at: directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let device = FileBackedBlockDevice(
            directory: directory,
            advertisedCapacity: advertisedCapacity,
            maxFileSize: options.maxFileSize
        )
        defer { device.cleanup() }   // always remove the test files

        var generator = SystemRandomNumberGenerator()
        let salt = UInt64.random(in: .min ... .max, using: &generator)

        return try CapacityTester(salt: salt).run(
            device: device,
            config: .init(totalBytes: total, chunkSize: options.chunkSize),
            isCancelled: isCancelled,
            onProgress: onProgress
        )
    }
}
