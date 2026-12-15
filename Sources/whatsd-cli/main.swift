import Foundation
import WhatSDCore
import WhatSDDarwinBackend

// Phase 0/1 CLI: read the inserted card and print its identity plus the
// free-tier counterfeit flag. Proves the read path end to end.

do {
    let cards = try readCards()
    guard !cards.isEmpty else {
        print("No SD card detected in the built-in reader.")
        exit(0)
    }
    for card in cards {
        printCard(card)
    }
} catch {
    FileHandle.standardError.write(Data("whatsd: \(error)\n".utf8))
    exit(1)
}

func readCards() throws -> [SDCard] {
    try ConnectedSDCardProvider().snapshot()
}

// MARK: - Output

func printCard(_ card: SDCard) {
    print("SD Card")
    print(String(repeating: "=", count: 40))
    line("Product", card.productName)
    line("Manufacturer", card.manufacturerDisplay)
    line("OEM ID", card.oemID)
    line("Type", card.cardType)
    line("Serial", card.serialNumber)
    line("Made", card.manufactureDate)
    line("Revision", card.productRevision)
    line("SD spec", card.specVersion)
    line("Capacity", card.capacityInBytes.map(formatCapacity))
    line("Speed class", card.printedSpeedClass)
    line("Connection", card.connection.rawValue)
    line("Write-protect", card.writeProtectEnabled.map { $0 ? "on (locked)" : "off" })
    if let link = card.link {
        line("Link", link.summary)
        if let host = link.hostSupportsUHSII, let cardUHS = link.cardSupportsUHSII, host, !cardUHS {
            line("Bottleneck", "card is not UHS-II; the reader supports it")
        }
    }
    if let bus = BusSectionRows.make(for: card) {
        print("\nBus")
        for row in bus.rows { line("  \(row.label)", row.value, width: 19) }
    }
    if let reader = card.reader {
        line("Reader", reader.name)
        line("Reader link", reader.linkSpeed)
    }

    for volume in card.volumes {
        print("\nVolume: \(volume.name ?? "Untitled")")
        line("  Filesystem", volume.fileSystem)
        line("  Size", volume.sizeInBytes.map(formatCapacity))
        line("  Free", volume.freeSpaceInBytes.map(formatCapacity))
        line("  Mount", volume.mountPoint)
    }

    let assessment = assessCounterfeit(card)
    print("\nAuthenticity: \(assessment.verdict.rawValue.uppercased())")
    for reason in assessment.reasons {
        print("  - \(reason)")
    }

    let guidance = usageGuidance(for: card)
    if !guidance.isEmpty {
        print("\nGood for")
        for line in guidance {
            print("  - \(line.text)")
        }
    }
    print("")
}

func line(_ label: String, _ value: String?, width: Int = 14) {
    guard let value, !value.isEmpty else { return }
    let padded = label.padding(toLength: max(width, label.count), withPad: " ", startingAt: 0)
    print("\(padded) \(value)")
}
