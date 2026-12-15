import Foundation
import IOKit
import WhatSDCore

/// Reads the built-in SD slot directly from IOKit (`AppleSDXCSlot`). This is the
/// rich path: it exposes the negotiated link, UHS-II support, the write-protect
/// switch, block count, and the Application ID (OID) that powers the strongest
/// counterfeit heuristic. None of these come through `system_profiler`.
///
/// Built-in slot only. USB readers do not publish AppleSDXCSlot; their degraded
/// path (DiskArbitration) is separate.
public struct IOKitSDCardProvider: SDCardSnapshotProvider {
    public init() {}

    public func snapshot() throws -> [SDCard] {
        guard let matching = IOServiceMatching("AppleSDXCSlot") else {
            throw SDCardError.parseFailed("could not build AppleSDXCSlot matching dictionary")
        }

        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard result == KERN_SUCCESS else {
            throw SDCardError.parseFailed("IOServiceGetMatchingServices failed (\(result))")
        }
        defer { IOObjectRelease(iterator) }

        let mounts = currentMountedVolumes()
        var cards: [SDCard] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            if let props = copyProperties(of: service), var card = mapSlotProperties(props) {
                // The slot's identity comes from IOKit; volumes come from the
                // disk layer. Stitch them together via the whole-disk BSD name.
                if let wholeDisk = wholeDiskBSDName(under: service, depth: 0) {
                    card.bsdName = wholeDisk
                    card.volumes = volumes(forWholeDisk: wholeDisk, in: mounts)
                }
                cards.append(card)
            }
            IOObjectRelease(service)
            service = IOIteratorNext(iterator)
        }
        return cards
    }

    /// Walk the slot's IOService children to find the whole-disk IOMedia and
    /// return its BSD name (e.g. "disk12").
    private func wholeDiskBSDName(under service: io_service_t, depth: Int) -> String? {
        // The IOMedia tree under a slot is only 2-3 levels deep; cap recursion
        // so a pathological registry tree cannot overflow the stack.
        guard depth < 16 else { return nil }

        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var child = IOIteratorNext(iterator)
        while child != 0 {
            if registryBool(child, "Whole") == true, let bsd = registryString(child, "BSD Name") {
                IOObjectRelease(child)
                return bsd
            }
            if let found = wholeDiskBSDName(under: child, depth: depth + 1) {
                IOObjectRelease(child)
                return found
            }
            IOObjectRelease(child)
            child = IOIteratorNext(iterator)
        }
        return nil
    }

    private func copyProperties(of service: io_service_t) -> [String: Any]? {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        let result = IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0)
        guard result == KERN_SUCCESS, let dict = unmanaged?.takeRetainedValue() else {
            return nil
        }
        return dict as? [String: Any]
    }
}

// MARK: - Mapping (pure, unit-tested against real card dumps)

/// Map an `AppleSDXCSlot` property dictionary to an `SDCard`. Returns nil when
/// no card is present. Kept free of IOKit calls so it can be tested with
/// fixtures captured from real hardware.
public func mapSlotProperties(_ props: [String: Any]) -> SDCard? {
    guard boolValue(props["Card Present"]) == true else { return nil }

    let characteristics = props["Card Characteristics"] as? [String: Any] ?? [:]

    let serialInt = intValue(characteristics["Serial Number"])
    let applicationID = intValue(characteristics["Application ID"])
    let blockCount = intValue(characteristics["Block Count"])

    let link = SDCardLink(
        busVoltageMV: intValue(props["Bus Voltage"]),
        baseFrequencyMHz: intValue(props["Base Frequency"]),
        busWidth: intValue(props["Bus Width"]),
        highestSpeedMode: intValue(props["Highest Speed Mode"]),
        hostSupportsUHSII: boolValue(props["Host Supports UHS-II"]),
        cardSupportsUHSII: boolValue(characteristics["UHS-II Supported"]),
        speedMode: stringValue(props["Speed Mode"]),
        clockMHz: intValue(props["Calculated Clock Frequency (MHz)"]),
        cardSpeedCapabilities: intValue(props["Card Speed Capabilities"])
            ?? intValue(characteristics["Card Speed Capabilities"])
    )

    return SDCard(
        productName: stringValue(characteristics["Product Name"]),
        manufacturerID: intValue(characteristics["Manufacturer ID"]),
        oemID: applicationID.flatMap(decodeOID),
        serialNumber: serialInt.map(formatSerial),
        manufactureDate: stringValue(characteristics["Manufacturing Date"]),
        productRevision: stringValue(characteristics["Product Revision Level"]),
        specVersion: stringValue(characteristics["Specification Version"]),
        capacityInBytes: blockCount.map { Int64($0) * 512 },
        printedSpeedClass: intValue(characteristics["Speed Class"]).flatMap(decodeSpeedClass),
        connection: .builtIn,
        cardType: stringValue(characteristics["Card Type"]),
        applicationID: applicationID,
        writeProtectEnabled: boolValue(characteristics["Write Protect Enabled"]),
        blockCount: blockCount,
        link: link
    )
}

// MARK: - Decoders

/// SD Status SPEED_CLASS field: 0/1/2/3/4 = Class 0/2/4/6/10.
/// We decode the raw integer ourselves; Apple's "Speed Class Description"
/// string is unreliable (it reads "Class 3" on genuine Class 10 cards).
func decodeSpeedClass(_ raw: Int) -> String? {
    switch raw {
    case 0: return "Class 0"
    case 1: return "Class 2"
    case 2: return "Class 4"
    case 3: return "Class 6"
    case 4: return "Class 10"
    default: return nil
    }
}

/// The CID Application ID is two bytes of ASCII (the OEM/OID). Decode to a
/// 2-character string when both bytes are printable; otherwise nil.
/// Format a 32-bit serial as 8-digit hex so leading zeros survive. An all-zero
/// serial must read "0x00000000" (not "0x0"), and a low serial like 0x000000FF
/// must not collapse to "0xff" and look like a repeated byte.
func formatSerial(_ value: Int) -> String {
    let hex = String(value, radix: 16)
    let padded = hex.count < 8 ? String(repeating: "0", count: 8 - hex.count) + hex : hex
    return "0x" + padded
}

func decodeOID(_ raw: Int) -> String? {
    let high = (raw >> 8) & 0xFF
    let low = raw & 0xFF
    let printable = 32 ... 126
    guard printable.contains(high), printable.contains(low) else { return nil }
    return String(UnicodeScalar(high)!) + String(UnicodeScalar(low)!)
}

// MARK: - Property coercion (CFDictionary bridges numbers/bools to NSNumber)

func boolValue(_ value: Any?) -> Bool? {
    if let bool = value as? Bool { return bool }
    if let number = value as? NSNumber { return number.boolValue }
    return nil
}

func intValue(_ value: Any?) -> Int? {
    if let int = value as? Int { return int }
    // NSNumber.intValue is 32-bit and truncates; int64Value preserves the full
    // width for byte sizes (DA media size) and large block counts.
    if let number = value as? NSNumber { return Int(number.int64Value) }
    return nil
}

func stringValue(_ value: Any?) -> String? {
    value as? String
}

func registryBool(_ entry: io_registry_entry_t, _ key: String) -> Bool? {
    guard let cf = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue()
    else { return nil }
    return boolValue(cf)
}

func registryString(_ entry: io_registry_entry_t, _ key: String) -> String? {
    guard let cf = IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue()
    else { return nil }
    return cf as? String
}
