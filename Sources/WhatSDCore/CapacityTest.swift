/// Storage the capacity test writes to and reads from. The real implementation
/// (free-space files, Phase B) lives in the backend; tests inject simulated
/// genuine / wraparound / black-hole cards. This protocol is the seam that makes
/// the detection engine testable with no hardware.
public protocol BlockDevice {
    /// Capacity the card advertises (what we are trying to verify).
    var capacityBytes: Int64 { get }
    func write(_ bytes: [UInt8], at offset: Int64) throws
    /// Must return exactly `count` bytes or throw. A short read is an error, not
    /// a partial success: the tester treats the requested length as authoritative.
    func read(count: Int, at offset: Int64) throws -> [UInt8]
}

public struct CapacityTestConfig: Sendable {
    /// How many bytes to test (e.g. free space minus a safety margin).
    public var totalBytes: Int64
    public var chunkSize: Int

    public init(totalBytes: Int64, chunkSize: Int = 4 << 20) {
        self.totalBytes = totalBytes
        self.chunkSize = chunkSize
    }
}

public enum CapacityPhase: Sendable {
    case writing
    case verifying
}

public struct CapacityProgress: Sendable {
    public var phase: CapacityPhase
    public var bytesDone: Int64
    public var totalBytes: Int64
}

public enum CapacityVerdict: Sendable, Equatable {
    case genuine
    case fake(realBytes: Int64)
    /// Nothing was tested (e.g. no free space), so authenticity is unknown.
    case inconclusive
}

public struct CapacityTestResult: Sendable, Equatable {
    public var advertisedBytes: Int64
    public var testedBytes: Int64
    /// Real-capacity estimate: the longest contiguous run of verified bytes.
    public var verifiedBytes: Int64
    public var firstFailureOffset: Int64?
    public var verdict: CapacityVerdict
}

public enum CapacityTestError: Error, Sendable {
    case cancelled
    case shortRead
}

/// Drives the capacity test against any `BlockDevice`: write the pattern across
/// the tested region, then read it all back and count how many bytes verify.
/// The verified-byte count is the real capacity estimate, which is robust to
/// both fake types:
///   - black-hole: the front verifies up to the real size, then reads zeros;
///   - wraparound: only the last pass survives, so the tail verifies and the
///     front is corrupted. Either way the *count* of good bytes is the real size,
///     which is why verification must scan everything, not stop at first failure.
public struct CapacityTester {
    let pattern: CapacityPattern

    public init(salt: UInt64) {
        self.pattern = CapacityPattern(salt: salt)
    }

    public func run(
        device: BlockDevice,
        config: CapacityTestConfig,
        isCancelled: () -> Bool = { false },
        onProgress: (CapacityProgress) -> Void = { _ in }
    ) throws -> CapacityTestResult {
        let total = max(0, config.totalBytes)
        let chunk = max(1, config.chunkSize)

        // Nothing to test (e.g. no free space) -> inconclusive, not a pass.
        guard total > 0 else {
            return CapacityTestResult(
                advertisedBytes: device.capacityBytes,
                testedBytes: 0,
                verifiedBytes: 0,
                firstFailureOffset: nil,
                verdict: .inconclusive
            )
        }

        // Write phase.
        var offset: Int64 = 0
        while offset < total {
            if isCancelled() { throw CapacityTestError.cancelled }
            let length = Int(min(Int64(chunk), total - offset))
            var buffer = [UInt8](repeating: 0, count: length)
            pattern.fill(&buffer, at: offset)
            try device.write(buffer, at: offset)
            offset += Int64(length)
            onProgress(CapacityProgress(phase: .writing, bytesDone: offset, totalBytes: total))
        }

        // Verify phase. Scan the whole region for the LONGEST contiguous run of
        // matching bytes (carried across chunk boundaries). That run length is
        // the real-capacity estimate, robust to both fakes: the front survives
        // for black-hole, the tail survives for wraparound, and isolated
        // coincidental matches can only form tiny runs.
        offset = 0
        var longestRun: Int64 = 0
        var carry: Int64 = 0
        var firstFailure: Int64?
        while offset < total {
            if isCancelled() { throw CapacityTestError.cancelled }
            let length = Int(min(Int64(chunk), total - offset))
            let buffer = try device.read(count: length, at: offset)
            guard buffer.count == length else { throw CapacityTestError.shortRead }
            let scan = pattern.scan(buffer, at: offset, carryRun: carry)
            if scan.longestRun > longestRun { longestRun = scan.longestRun }
            carry = scan.trailingRun
            if firstFailure == nil { firstFailure = scan.firstMismatch }
            offset += Int64(length)
            onProgress(CapacityProgress(phase: .verifying, bytesDone: offset, totalBytes: total))
        }

        let verdict: CapacityVerdict = longestRun >= total ? .genuine : .fake(realBytes: longestRun)
        return CapacityTestResult(
            advertisedBytes: device.capacityBytes,
            testedBytes: total,
            verifiedBytes: longestRun,
            firstFailureOffset: firstFailure,
            verdict: verdict
        )
    }
}
