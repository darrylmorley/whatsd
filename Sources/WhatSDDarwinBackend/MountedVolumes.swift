import Foundation
import Darwin
import WhatSDCore

/// A mounted volume tied back to the whole disk it lives on.
struct MountedVolume {
    let device: String      // e.g. "disk12s1"
    let wholeDisk: String   // e.g. "disk12"
    let volume: SDCardVolume
}

/// Reduce a partition device name to its whole-disk name: "disk12s1" -> "disk12".
/// Accepts an optional "/dev/" prefix. Pure; unit-tested.
public func wholeDiskName(forBSDDevice device: String) -> String {
    var name = device
    if name.hasPrefix("/dev/") { name = String(name.dropFirst(5)) }
    guard name.hasPrefix("disk") else { return name }

    var digits = ""
    for character in name.dropFirst(4) {
        if character.isNumber { digits.append(character) } else { break }
    }
    return digits.isEmpty ? name : "disk\(digits)"
}

/// The volumes belonging to a given whole disk. Pure; unit-tested.
func volumes(forWholeDisk wholeDisk: String, in mounts: [MountedVolume]) -> [SDCardVolume] {
    mounts.filter { $0.wholeDisk == wholeDisk }.map(\.volume)
}

/// Snapshot every mounted volume on the system via getmntinfo. Free space comes
/// from statfs (DiskArbitration does not provide it).
func currentMountedVolumes() -> [MountedVolume] {
    var buffer: UnsafeMutablePointer<statfs>?
    // MNT_NOWAIT returns cached info without forcing a (blocking) filesystem
    // refresh, which is what a UI tool wants.
    let count = getmntinfo(&buffer, MNT_NOWAIT)
    guard count > 0, let entries = buffer else { return [] }

    var result: [MountedVolume] = []
    for index in 0 ..< Int(count) {
        var entry = entries[index]

        let device = fixedArrayToString(&entry.f_mntfromname)
        guard device.hasPrefix("/dev/disk") else { continue }
        let bsdDevice = String(device.dropFirst(5))   // strip "/dev/"

        let mountPoint = fixedArrayToString(&entry.f_mntonname)
        let fileSystem = fixedArrayToString(&entry.f_fstypename)
        let blockSize = Int64(entry.f_bsize)
        let writable = (entry.f_flags & UInt32(MNT_RDONLY)) == 0

        let volume = SDCardVolume(
            name: (mountPoint as NSString).lastPathComponent,
            fileSystem: fileSystem,
            sizeInBytes: Int64(entry.f_blocks) * blockSize,
            // f_bavail (free to non-root) is the honest "free" number; f_bfree
            // includes reserved blocks and overstates available space.
            freeSpaceInBytes: Int64(entry.f_bavail) * blockSize,
            mountPoint: mountPoint,
            writable: writable
        )
        result.append(MountedVolume(
            device: bsdDevice,
            wholeDisk: wholeDiskName(forBSDDevice: bsdDevice),
            volume: volume
        ))
    }
    return result
}

/// Read a fixed-size C char array (a Swift homogeneous tuple) as a String.
private func fixedArrayToString<T>(_ tuple: inout T) -> String {
    withUnsafePointer(to: &tuple) { pointer in
        pointer.withMemoryRebound(to: CChar.self, capacity: MemoryLayout<T>.size) {
            String(cString: $0)
        }
    }
}
