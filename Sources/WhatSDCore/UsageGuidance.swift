import Foundation

/// One line of "Good for" guidance.
public struct GuidanceLine: Sendable, Equatable {
    public enum Tone: Sendable, Equatable { case good, caution, info }
    public var tone: Tone
    public var text: String

    public init(tone: Tone, text: String) {
        self.tone = tone
        self.text = text
    }
}

/// Plain-English "Good for" guidance from what the card and macOS report.
/// Pure: no I/O, nothing measured. See planning/good-for.md for the rules.
///
/// The card only reports its basic speed class (Class 2–10). The UHS, video
/// and app badges are not readable, so the guidance never claims a card has
/// no rating, only that WhatSD couldn't read one.
public func usageGuidance(for card: SDCard) -> [GuidanceLine] {
    var lines: [GuidanceLine] = []
    let suspect = assessCounterfeit(card).verdict == .suspect

    let speed = speedLines(for: card, suspect: suspect)
    // Warn only when a rating is actually shown; otherwise there is nothing
    // to distrust.
    if suspect, speed.showsRating {
        lines.append(GuidanceLine(
            tone: .caution,
            text: "The card\u{2019}s identity looks faked, so its speed rating may be false."
        ))
    }
    lines += speed.lines
    lines += fileSystemLines(for: card.volumes)
    if card.writeProtectEnabled == true {
        lines.append(GuidanceLine(
            tone: .caution,
            text: "The lock switch is on, so nothing can be saved to the card."
        ))
    }
    if let line = linkLine(for: card) { lines.append(line) }
    return lines
}

// MARK: - Speed class

/// `showsRating` is true when a "Rated for" line is included.
private func speedLines(for card: SDCard, suspect: Bool) -> (lines: [GuidanceLine], showsRating: Bool) {
    let printed = (card.printedSpeedClass ?? "").trimmingCharacters(in: .whitespaces)
    let compact = printed.lowercased().filter { !$0.isWhitespace }
    // Class 0 means the SPEED_CLASS field is unset; a UHS or video card can
    // still read this way, so it's "couldn't read", never "unrated".
    // `parse` returns nil for it today; the explicit check keeps a 0 MB/s
    // row out of the table if a Class 0 case is ever added to `SpeedClass`.
    guard compact != "class0", let speedClass = SpeedClass.parse(printed) else {
        return ([unreadableClassLine(for: card.connection)], false)
    }
    // App classes make no video claim.
    guard speedClass.family != .app else { return ([], false) }

    let floor = speedClass.minSequentialWriteMBps
    let uses: String
    switch floor {
    case ..<4: uses = "Rated for photos and standard-definition video"
    case ..<10: uses = "Rated for photos and HD video"
    case ..<30: uses = "Rated for photos and Full HD (1080p) video"
    case ..<60: uses = "Rated for photos and 4K video"
    default: uses = "Rated for photos, 4K and 8K video"
    }
    let tone: GuidanceLine.Tone = (suspect || floor < 4) ? .info : .good
    var lines = [GuidanceLine(tone: tone, text: uses + (suspect ? " if the card is genuine." : "."))]

    if speedClass.family == .speed, floor < 30 {
        lines.append(GuidanceLine(
            tone: .info,
            text: "4K video needs U3 or V30. Cards don\u{2019}t report those badges, so check the label."
        ))
    }
    return (lines, true)
}

private func unreadableClassLine(for connection: ReaderConnection) -> GuidanceLine {
    switch connection {
    case .usb:
        return GuidanceLine(
            tone: .info,
            text: "This reader doesn\u{2019}t show the card\u{2019}s speed class. If your Mac has an SD slot, use it to see it."
        )
    case .builtIn, .unknown:
        return GuidanceLine(
            tone: .info,
            text: "WhatSD couldn\u{2019}t read a speed class from the card. Check its label for the rating."
        )
    }
}

// MARK: - File system

private func fileSystemLines(for volumes: [SDCardVolume]) -> [GuidanceLine] {
    var lines: [GuidanceLine] = []
    for volume in volumes {
        guard let line = fileSystemLine(for: volume), !lines.contains(line) else { continue }
        lines.append(line)
    }
    return lines
}

/// The match order matters: "exfat" contains "fat", and third-party NTFS
/// drivers ("ufsd_NTFS") must not reach the later rules.
private func fileSystemLine(for volume: SDCardVolume) -> GuidanceLine? {
    guard let name = volume.fileSystem?.lowercased(), !name.isEmpty else { return nil }
    if name.contains("exfat") {
        return GuidanceLine(tone: .info, text: "exFAT: no 4 GB file-size limit.")
    }
    if name.contains("ntfs") {
        if volume.writable == false {
            return GuidanceLine(tone: .caution, text: "NTFS: read-only on this Mac, and most cameras can\u{2019}t use it.")
        }
        return GuidanceLine(tone: .caution, text: "NTFS: most cameras can\u{2019}t use it.")
    }
    if name.contains("apfs") || name.contains("hfs") {
        return GuidanceLine(
            tone: .caution,
            text: "Formatted for Macs only. Most cameras can\u{2019}t use it, so format it in the camera first."
        )
    }
    if name.contains("msdos") || name.contains("fat") {
        return GuidanceLine(tone: .info, text: "FAT: files over 4 GB can\u{2019}t be saved to it.")
    }
    return nil
}

// MARK: - Link

/// The bus ceiling for a High Speed or Default Speed link in the built-in
/// reader. This is about this Mac, never the camera. UHS modes add nothing.
private func linkLine(for card: SDCard) -> GuidanceLine? {
    guard card.connection == .builtIn,
          let mode = card.link?.busMode,
          mode.isUHS == false,
          let top = mode.topSpeedMBps else { return nil }
    return GuidanceLine(
        tone: .info,
        text: "The card runs in \(mode.displayName) mode here, so transfers can\u{2019}t go above about \(BusMode.formatMBps(top)) MB/s."
    )
}
