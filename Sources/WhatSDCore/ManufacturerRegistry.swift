/// Maps SD Manufacturer IDs (MID, from the card's CID register) to a human
/// name. A card whose MID is absent here is a counterfeit signal.
///
/// IMPORTANT: there is no fully public official SD MID registry (the SD
/// Association controls it). This list is curated from:
///   - the Linux kernel (drivers/mmc/core/card.h), SD-confirmed MIDs only;
///   - first-hand reads of known-genuine cards;
///   - well-cited community lists.
/// SD and eMMC use DIFFERENT MID registries, so eMMC-only kernel constants
/// (e.g. 0x11 Toshiba, 0x15 Samsung, 0x70 Kingston) are deliberately excluded:
/// importing them would mislabel SD cards. Absence is a flag, not proof.
public struct ManufacturerRegistry: Sendable {
    public static let shared = ManufacturerRegistry()

    private let names: [Int: String]

    public init(names: [Int: String] = ManufacturerRegistry.seed) {
        self.names = names
    }

    public func name(for mid: Int) -> String? {
        names[mid]
    }

    public var knownIDs: Set<Int> {
        Set(names.keys)
    }

    /// SD manufacturer IDs. Source noted per entry: [kernel] = Linux
    /// drivers/mmc/core/card.h SD-confirmed; [card] = read from a known-genuine
    /// card; [community] = widely-cited community lists.
    public static let seed: [Int: String] = [
        0x01: "Panasonic",            // [community]
        0x02: "Toshiba / Kioxia",     // [card] confirmed from a genuine Toshiba SD
        0x03: "SanDisk",              // [kernel] CID_MANFID_SANDISK_SD, [community]
        0x09: "ATP",                  // [kernel] CID_MANFID_ATP
        0x12: "Gigastone",            // [kernel] CID_MANFID_GIGASTONE
        0x1b: "Samsung",              // [community] (eMMC Samsung is 0x15, different)
        0x27: "Apacer",               // [kernel] CID_MANFID_APACER (was wrongly "Phison")
        0x28: "Lexar",                // [community]
        0x41: "Kingston",             // [community] (Kingston also seen at 0x9F)
        0x5d: "Swissbit",             // [kernel] CID_MANFID_SWISSBIT
        0x74: "Transcend",            // [community]
        0x82: "Sony",                 // [community]
        0x9c: "Angelbird / Hosea",    // [community]
        0x9f: "Kingston",             // [kernel] CID_MANFID_KINGSTON_SD
    ]
}
