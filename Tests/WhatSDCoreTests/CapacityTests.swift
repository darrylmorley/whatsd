import XCTest
@testable import WhatSDCore

/// A simulated card backing the capacity test. `realBytes` is the true storage;
/// `capacityBytes` is what it claims. The mode models how writes past the real
/// storage behave.
private final class SimulatedCard: BlockDevice {
    enum Mode { case genuine, wraparound, blackHole }

    let capacityBytes: Int64
    let realBytes: Int64
    let mode: Mode
    private var storage: [UInt8]

    init(capacityBytes: Int64, realBytes: Int64, mode: Mode) {
        precondition(realBytes > 0 && realBytes <= capacityBytes)
        if mode == .genuine { precondition(realBytes == capacityBytes) }
        self.capacityBytes = capacityBytes
        self.realBytes = realBytes
        self.mode = mode
        self.storage = [UInt8](repeating: 0, count: Int(realBytes))
    }

    /// Map an absolute address to a real storage index, or nil if it falls into
    /// a black hole. Traps on out-of-advertised-bounds access so a tester bug
    /// that reads/writes past the card is caught by the tests.
    private func slot(_ absolute: Int64) -> Int? {
        precondition(absolute >= 0 && absolute < capacityBytes, "access past advertised capacity")
        if absolute < realBytes { return Int(absolute) }
        switch mode {
        case .genuine: return Int(absolute)            // unreachable: realBytes == capacity
        case .wraparound: return Int(absolute % realBytes)
        case .blackHole: return nil
        }
    }

    func write(_ bytes: [UInt8], at offset: Int64) throws {
        for i in 0 ..< bytes.count {
            if let s = slot(offset + Int64(i)) { storage[s] = bytes[i] }
        }
    }

    func read(count: Int, at offset: Int64) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: count)
        for i in 0 ..< count {
            if let s = slot(offset + Int64(i)) { out[i] = storage[s] }
        }
        return out
    }
}

final class CapacityPatternTests: XCTestCase {
    func testRoundTripVerifies() {
        let pattern = CapacityPattern(salt: 42)
        var buffer = [UInt8](repeating: 0, count: 1000)
        pattern.fill(&buffer, at: 8192)
        XCTAssertNil(pattern.firstMismatch(buffer, at: 8192))
    }

    func testDetectsFlippedByte() {
        let pattern = CapacityPattern(salt: 42)
        var buffer = [UInt8](repeating: 0, count: 1000)
        pattern.fill(&buffer, at: 8192)
        buffer[500] ^= 0xFF
        XCTAssertEqual(pattern.firstMismatch(buffer, at: 8192), 8192 + 500)
    }

    func testDetectsDataFromWrongOffset() {
        // A buffer stamped for offset 0 must not verify at another offset; this is
        // the essence of wraparound detection.
        let pattern = CapacityPattern(salt: 42)
        var buffer = [UInt8](repeating: 0, count: 1000)
        pattern.fill(&buffer, at: 0)
        XCTAssertNotNil(pattern.firstMismatch(buffer, at: 4096))
    }

    func testDifferentSaltsDiffer() {
        var a = [UInt8](repeating: 0, count: 64)
        var b = [UInt8](repeating: 0, count: 64)
        CapacityPattern(salt: 1).fill(&a, at: 0)
        CapacityPattern(salt: 2).fill(&b, at: 0)
        XCTAssertNotEqual(a, b)
    }
}

final class CapacityTesterTests: XCTestCase {
    private let chunk = 4096

    func testGenuineCardVerifies() throws {
        let capacity = Int64(64 * chunk)
        let card = SimulatedCard(capacityBytes: capacity, realBytes: capacity, mode: .genuine)
        let result = try CapacityTester(salt: 0xABCDEF)
            .run(device: card, config: .init(totalBytes: capacity, chunkSize: chunk))

        XCTAssertEqual(result.verdict, .genuine)
        XCTAssertEqual(result.verifiedBytes, capacity)
        XCTAssertNil(result.firstFailureOffset)
    }

    func testBlackHoleFakeDetected() throws {
        let capacity = Int64(64 * chunk)
        let real = Int64(16 * chunk)
        let card = SimulatedCard(capacityBytes: capacity, realBytes: real, mode: .blackHole)
        let result = try CapacityTester(salt: 7)
            .run(device: card, config: .init(totalBytes: capacity, chunkSize: chunk))

        XCTAssertEqual(result.verdict, .fake(realBytes: real))
        XCTAssertEqual(result.verifiedBytes, real)
        // Black-hole: the front verifies, then the first zero block is the real size.
        XCTAssertEqual(result.firstFailureOffset, real)
    }

    func testWraparoundFakeDetected() throws {
        let capacity = Int64(64 * chunk)
        let real = Int64(16 * chunk)
        let card = SimulatedCard(capacityBytes: capacity, realBytes: real, mode: .wraparound)
        let result = try CapacityTester(salt: 7)
            .run(device: card, config: .init(totalBytes: capacity, chunkSize: chunk))

        XCTAssertEqual(result.verdict, .fake(realBytes: real))
        XCTAssertEqual(result.verifiedBytes, real)
        // Wraparound: the end overwrote the beginning, so the first failure is at 0.
        XCTAssertEqual(result.firstFailureOffset, 0)
    }

    // Non-aligned cases: real size mid-chunk, total not a multiple of real. These
    // are where the old prefix-counting under-reported (the wraparound bug).
    func testWraparoundNonAlignedExact() throws {
        let capacity = Int64(64 * chunk)
        let real = Int64(16 * chunk) + 100        // not chunk-aligned
        let card = SimulatedCard(capacityBytes: capacity, realBytes: real, mode: .wraparound)
        let result = try CapacityTester(salt: 9)
            .run(device: card, config: .init(totalBytes: capacity, chunkSize: chunk))

        XCTAssertEqual(result.verdict, .fake(realBytes: real))
        XCTAssertEqual(result.verifiedBytes, real)   // tail run is exactly the real size
    }

    func testBlackHoleNonAligned() throws {
        let capacity = Int64(64 * chunk)
        let real = Int64(16 * chunk) + 123         // real size mid-chunk
        let card = SimulatedCard(capacityBytes: capacity, realBytes: real, mode: .blackHole)
        let result = try CapacityTester(salt: 9)
            .run(device: card, config: .init(totalBytes: capacity, chunkSize: chunk))

        // The estimate may run a few bytes past `real` where the pattern byte is
        // coincidentally zero, so allow a small slack.
        guard case let .fake(realBytes) = result.verdict else {
            return XCTFail("expected fake, got \(result.verdict)")
        }
        XCTAssertGreaterThanOrEqual(realBytes, real)
        XCTAssertLessThan(realBytes, real + 16)
    }

    func testCancellationThrows() {
        let capacity = Int64(64 * chunk)
        let card = SimulatedCard(capacityBytes: capacity, realBytes: capacity, mode: .genuine)
        var ticks = 0
        XCTAssertThrowsError(
            try CapacityTester(salt: 1).run(
                device: card,
                config: .init(totalBytes: capacity, chunkSize: chunk),
                isCancelled: { ticks += 1; return ticks > 3 }
            )
        ) { error in
            XCTAssertEqual(error as? CapacityTestError, .cancelled)
        }
    }

    func testProgressReachesTotalForBothPhases() throws {
        let capacity = Int64(8 * chunk)
        let card = SimulatedCard(capacityBytes: capacity, realBytes: capacity, mode: .genuine)
        var lastWrite: Int64 = 0
        var lastVerify: Int64 = 0
        _ = try CapacityTester(salt: 3).run(
            device: card,
            config: .init(totalBytes: capacity, chunkSize: chunk),
            onProgress: { p in
                switch p.phase {
                case .writing: lastWrite = p.bytesDone
                case .verifying: lastVerify = p.bytesDone
                }
            }
        )
        XCTAssertEqual(lastWrite, capacity)
        XCTAssertEqual(lastVerify, capacity)
    }

    func testShortReadThrows() {
        let card = ShortReadCard(capacityBytes: Int64(8 * chunk))
        XCTAssertThrowsError(
            try CapacityTester(salt: 1).run(
                device: card,
                config: .init(totalBytes: Int64(8 * chunk), chunkSize: chunk)
            )
        ) { error in
            XCTAssertEqual(error as? CapacityTestError, .shortRead)
        }
    }

    func testZeroBytesIsInconclusive() throws {
        let card = SimulatedCard(capacityBytes: Int64(8 * chunk), realBytes: Int64(8 * chunk), mode: .genuine)
        let result = try CapacityTester(salt: 1).run(device: card, config: .init(totalBytes: 0, chunkSize: chunk))
        XCTAssertEqual(result.verdict, .inconclusive)
    }
}

/// A device that returns one byte short on read, to exercise the short-read guard.
private final class ShortReadCard: BlockDevice {
    let capacityBytes: Int64
    init(capacityBytes: Int64) { self.capacityBytes = capacityBytes }
    func write(_ bytes: [UInt8], at offset: Int64) throws {}
    func read(count: Int, at offset: Int64) throws -> [UInt8] {
        [UInt8](repeating: 0, count: max(0, count - 1))
    }
}
