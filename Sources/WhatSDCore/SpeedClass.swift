/// The SD Association's printed speed classes and the floors they promise.
/// Free: parsing the printed class feeds the "Good for" guidance. Comparing
/// measured speed-test numbers to these floors is Pro (WhatSDPro/Engine).

/// The four badge families printed on cards.
public enum SpeedClassFamily: String, Sendable, CaseIterable {
    case speed      // C2 / C4 / C6 / C10
    case uhs        // U1 / U3
    case video      // V6 / V10 / V30 / V60 / V90
    case app        // A1 / A2
}

/// Every class a card can print, with the floor it promises.
public enum SpeedClass: String, Sendable, CaseIterable, Equatable {
    case c2 = "Class 2"
    case c4 = "Class 4"
    case c6 = "Class 6"
    case c10 = "Class 10"
    case u1 = "U1"
    case u3 = "U3"
    case v6 = "V6"
    case v10 = "V10"
    case v30 = "V30"
    case v60 = "V60"
    case v90 = "V90"
    case a1 = "A1"
    case a2 = "A2"

    public var family: SpeedClassFamily {
        switch self {
        case .c2, .c4, .c6, .c10: return .speed
        case .u1, .u3: return .uhs
        case .v6, .v10, .v30, .v60, .v90: return .video
        case .a1, .a2: return .app
        }
    }

    /// Minimum sustained sequential write, in decimal MB/s (the spec's unit).
    public var minSequentialWriteMBps: Double {
        switch self {
        case .c2: return 2
        case .c4: return 4
        case .c6, .v6: return 6
        case .c10, .u1, .v10, .a1, .a2: return 10
        case .u3, .v30: return 30
        case .v60: return 60
        case .v90: return 90
        }
    }

    /// Minimum random 4 KiB IOPS, App classes only.
    public var minRandomReadIOPS: Double? {
        switch self {
        case .a1: return 1500
        case .a2: return 4000
        default: return nil
        }
    }

    public var minRandomWriteIOPS: Double? {
        switch self {
        case .a1: return 500
        case .a2: return 2000
        default: return nil
        }
    }

    /// Parse a printed-class string as macOS reports it (`SDCard.printedSpeedClass`,
    /// e.g. "Class 10") or as commonly written ("U3", "V30", "A2", "class10").
    public static func parse(_ printed: String) -> SpeedClass? {
        let compact = printed
            .lowercased()
            .filter { !$0.isWhitespace }
        // "Class N" collapses to "classN"; badges are already compact.
        for candidate in SpeedClass.allCases {
            let key = candidate.rawValue.lowercased().filter { !$0.isWhitespace }
            if compact == key { return candidate }
        }
        // Bare "cN" for the basic speed class, e.g. "c10".
        if compact.hasPrefix("c"), let number = Int(compact.dropFirst()) {
            switch number {
            case 2: return .c2
            case 4: return .c4
            case 6: return .c6
            case 10: return .c10
            default: return nil
            }
        }
        return nil
    }
}
