/// A deterministic, position-stamped fill pattern for the capacity test. Each
/// byte's value is derived from its absolute offset plus a per-run salt, so:
///   - a flipped/black-hole byte fails to verify (reads zeros/garbage), and
///   - a wrapped-around block fails because it carries another offset's stamp.
/// The salt (random per run) stops a card being pre-seeded to pass.
///
/// Pure and fully unit-testable.
public struct CapacityPattern: Sendable {
    public let salt: UInt64

    public init(salt: UInt64) {
        self.salt = salt
    }

    /// Fill `buffer` with the pattern for the region starting at `offset`.
    public func fill(_ buffer: inout [UInt8], at offset: Int64) {
        let count = buffer.count
        apply(count: count, at: offset) { index, expected in
            buffer[index] = expected
        }
    }

    /// First absolute offset in `buffer` (placed at `offset`) that does not match
    /// the expected pattern, or nil if every byte matches.
    public func firstMismatch(_ buffer: [UInt8], at offset: Int64) -> Int64? {
        var mismatch: Int64?
        apply(count: buffer.count, at: offset) { index, expected in
            if mismatch == nil, buffer[index] != expected {
                mismatch = offset + Int64(index)
            }
        }
        return mismatch
    }

    /// Result of scanning a buffer for contiguous matching runs.
    public struct RunScan: Sendable, Equatable {
        /// Longest contiguous run of matching bytes seen (including a run carried
        /// in from the previous buffer).
        public var longestRun: Int64
        /// Length of the matching run at the very end of this buffer, to carry
        /// into the next buffer.
        public var trailingRun: Int64
        /// First absolute offset that did not match, if any.
        public var firstMismatch: Int64?
    }

    /// Scan `buffer` (placed at `offset`) for the longest contiguous run of
    /// matching bytes. `carryRun` is the length of a matching run ending exactly
    /// at the byte before this buffer, so runs spanning buffers are measured.
    ///
    /// The longest run is the real-capacity signal: it equals the true size for
    /// both black-hole fakes (the intact front) and wraparound fakes (the intact
    /// tail), and isolated coincidental matches (e.g. zero bytes in the
    /// black-hole zone) can only form tiny runs.
    public func scan(_ buffer: [UInt8], at offset: Int64, carryRun: Int64) -> RunScan {
        var current = carryRun
        var longest = carryRun
        var firstMismatch: Int64?
        apply(count: buffer.count, at: offset) { index, expected in
            if buffer[index] == expected {
                current += 1
                if current > longest { longest = current }
            } else {
                current = 0
                if firstMismatch == nil { firstMismatch = offset + Int64(index) }
            }
        }
        return RunScan(longestRun: longest, trailingRun: current, firstMismatch: firstMismatch)
    }

    // MARK: - Internals

    /// Invoke `body(localIndex, expectedByte)` for each byte of a `count`-byte
    /// region starting at absolute `offset`. The expected byte is the
    /// (offset % 8)-th byte of the 8-byte word stamped at the aligned position.
    private func apply(count: Int, at offset: Int64, _ body: (Int, UInt8) -> Void) {
        var alignedOffset: Int64 = -1
        var wordBytes = [UInt8](repeating: 0, count: 8)
        for index in 0 ..< count {
            let absolute = offset + Int64(index)
            // Bitwise, not signed `%`: `& ~7` floors to a multiple of 8 and
            // `& 7` gives a byte index in 0...7, both correct even for negative
            // offsets (signed `%` would yield a negative index and crash).
            let aligned = absolute & ~7
            if aligned != alignedOffset {
                alignedOffset = aligned
                let word = Self.splitmix64(salt ^ UInt64(bitPattern: aligned)).littleEndian
                withUnsafeBytes(of: word) { raw in
                    for k in 0 ..< 8 { wordBytes[k] = raw[k] }
                }
            }
            body(index, wordBytes[Int(absolute & 7)])
        }
    }

    /// splitmix64: a fast, well-distributed bijection. Bijective so distinct
    /// offsets always produce distinct words (no accidental collisions).
    static func splitmix64(_ input: UInt64) -> UInt64 {
        var z = input &+ 0x9E37_79B9_7F4A_7C15
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
