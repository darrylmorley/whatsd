import Foundation
import DiskArbitration
import WhatSDCore

/// The degraded path: an SD card inserted via a USB card reader. The reader's
/// bridge chip hides the card's CID registers, so we get capacity and volumes
/// but no identity. The counterfeit verdict will be `.unknown` ("your reader
/// hides it"), which is the WhatCable weakest-link story.
///
/// NOT YET VALIDATED ON HARDWARE. Telling a USB card reader apart from a generic
/// USB stick is heuristic (see `looksLikeCardReader`). Test with a real reader
/// and a card before trusting this path; the heuristic will need tuning against
/// real vendor/model strings.
public struct USBCardReaderProvider: SDCardSnapshotProvider {
    public init() {}

    public func snapshot() throws -> [SDCard] {
        guard let session = DASessionCreate(kCFAllocatorDefault) else { return [] }
        let mounts = currentMountedVolumes()

        var cards: [SDCard] = []
        for wholeDisk in Set(mounts.map(\.wholeDisk)) {
            guard
                let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, wholeDisk),
                let description = DADiskCopyDescription(disk) as? [String: Any]
            else { continue }

            let proto = description[kDADiskDescriptionDeviceProtocolKey as String] as? String
            let removable = boolValue(description[kDADiskDescriptionMediaRemovableKey as String]) ?? false
            let vendor = trimmed(description[kDADiskDescriptionDeviceVendorKey as String] as? String)
            let model = trimmed(description[kDADiskDescriptionDeviceModelKey as String] as? String)

            guard proto == "USB", removable, looksLikeCardReader(vendor: vendor, model: model) else { continue }

            let size = intValue(description[kDADiskDescriptionMediaSizeKey as String]).map(Int64.init)
            let name = [vendor, model].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")

            cards.append(SDCard(
                productName: name.isEmpty ? "USB card reader" : name,
                capacityInBytes: size,
                connection: .usb,
                volumes: volumes(forWholeDisk: wholeDisk, in: mounts)
            ))
        }
        return cards
    }
}

/// Heuristic: does this USB device's vendor/model read like a card reader rather
/// than a flash drive or external SSD? Conservative and admittedly imperfect.
func looksLikeCardReader(vendor: String?, model: String?) -> Bool {
    let text = "\(vendor ?? "") \(model ?? "")".lowercased()
    // No bare "reader": it would match barcode/PDF/DVD readers. Card-specific
    // patterns only.
    let keywords = [
        "card reader", "cardreader", "sd/mmc", "sdxc reader", "sdhc reader",
        "sd reader", "mmc reader", "crw", "cfexpress", "compactflash",
    ]
    return keywords.contains { text.contains($0) }
}

private func trimmed(_ value: String?) -> String? {
    value?.trimmingCharacters(in: .whitespaces)
}
