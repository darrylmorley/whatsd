/// The free-tier authenticity signal. This is the "suspicion" half of fake
/// detection: cheap heuristics from the card's identity. The definitive proof
/// (a full write/verify capacity test) is a separate Pro feature.
public enum CounterfeitVerdict: String, Sendable, Codable {
    case genuine   // identity looks plausible
    case suspect   // one or more red flags
    case unknown   // identity not exposed (e.g. USB reader), cannot assess
}

public struct CounterfeitAssessment: Sendable, Equatable, Codable {
    public var verdict: CounterfeitVerdict
    public var reasons: [String]

    public init(verdict: CounterfeitVerdict, reasons: [String]) {
        self.verdict = verdict
        self.reasons = reasons
    }
}

/// Assess a card's authenticity from its identity alone. Never writes to the
/// card. This is the free-tier flag, not a guarantee.
public func assessCounterfeit(
    _ card: SDCard,
    registry: ManufacturerRegistry = .shared
) -> CounterfeitAssessment {
    // USB readers hide the card's identity, so there is nothing to assess.
    // Say so plainly rather than guessing. "No identity" means none of the CID
    // fields came through, not just one specific field.
    let hasNoIdentity = card.manufacturerID == nil
        && card.serialNumber == nil
        && card.applicationID == nil
    if hasNoIdentity {
        return CounterfeitAssessment(verdict: .unknown, reasons: [
            "The reader did not expose the card's identity (common with USB readers), so authenticity cannot be assessed. Try the built-in SD slot.",
        ])
    }

    var reasons: [String] = []

    if let mid = card.manufacturerID {
        if registry.name(for: mid) == nil {
            reasons.append("Manufacturer ID 0x\(String(mid, radix: 16)) is not a recognised SD manufacturer.")
        }
    } else {
        reasons.append("The card did not report a manufacturer ID.")
    }

    if let serial = card.serialNumber, isLowEntropySerial(serial) {
        reasons.append("Serial number \(serial) follows a repeating pattern, common on faked cards.")
    }

    // OID checks: flag both an implausible decoded OID and a raw Application ID
    // that was present but did not decode to printable letters at all.
    if let oid = card.oemID, !isPlausibleOID(oid) {
        reasons.append("OEM ID \"\(oid)\" is not the two manufacturer letters a genuine card carries.")
    } else if card.oemID == nil, card.applicationID != nil {
        reasons.append("The card's OEM ID did not decode to the two manufacturer letters a genuine card carries.")
    }

    let verdict: CounterfeitVerdict = reasons.isEmpty ? .genuine : .suspect
    return CounterfeitAssessment(verdict: verdict, reasons: reasons)
}

/// A genuine card's OID (decoded from the CID Application ID) is two ASCII
/// letters, the manufacturer's initials (e.g. "TM" for Toshiba Memory). Fakes
/// often carry punctuation or non-letters (e.g. "#E" from 0x2345).
public func isPlausibleOID(_ oid: String) -> Bool {
    let chars = Array(oid)
    guard chars.count == 2 else { return false }
    return chars.allSatisfy { $0.isLetter && $0.isASCII }
}

/// A genuine SD serial is a 32-bit value that looks random. Faked cards often
/// ship a constant or repeating byte pattern (e.g. 0x26262626 or 0x00000000).
/// Returns true when every byte of the serial is identical.
public func isLowEntropySerial(_ serial: String) -> Bool {
    var hex = serial.lowercased()
    if hex.hasPrefix("0x") { hex.removeFirst(2) }
    guard !hex.isEmpty, hex.allSatisfy({ $0.isHexDigit }) else { return false }

    // SD serials are 32-bit (8 hex digits). Left-pad so leading zeros are not
    // lost: "0x0" must be treated as the all-zero serial 0x00000000 (a classic
    // counterfeit signature), and "0xff" must NOT look like a repeated byte.
    if hex.count < 8 { hex = String(repeating: "0", count: 8 - hex.count) + hex }
    if hex.count % 2 != 0 { hex = "0" + hex }

    let chars = Array(hex)
    var bytes: Set<String> = []
    for i in stride(from: 0, to: chars.count, by: 2) {
        bytes.insert(String(chars[i ..< i + 2]))
    }
    return bytes.count <= 1
}
