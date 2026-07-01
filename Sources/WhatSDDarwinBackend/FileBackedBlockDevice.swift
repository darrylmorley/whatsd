import Foundation
import Darwin
import WhatSDCore

public enum CapacityIOError: Error, Sendable, Equatable {
    case openFailed(path: String, errno: Int32)
    /// F_NOCACHE could not be set; the test cannot run validly (cached reads
    /// would let a fake card pass), so this is fatal rather than silent.
    case cacheBypassUnavailable(errno: Int32)
    case writeFailed(errno: Int32)
    case readFailed(errno: Int32)
    case syncFailed(errno: Int32)
    case shortRead
    case misalignedAccess
    case invalidOptions
}

/// The real `BlockDevice` for the capacity test: writes the pattern into a set
/// of files in the card's free space, reads them back, and cleans up.
///
/// Correctness essentials:
///   - `F_NOCACHE` on every fd so reads come from the card, not the unified
///     buffer cache. If it cannot be set we throw, never fall back to cached IO.
///   - durability barrier before reading: `F_FULLFSYNC` where supported, else
///     `fsync` (FAT32/exFAT, i.e. every SD card, do not support F_FULLFSYNC).
///     Note: neither can force the card controller's own volatile cache to
///     commit; an eject/reinsert before verify is the only fully adversarial
///     guarantee.
///
/// Files are capped at `maxFileSize` (a multiple of the tester's chunk size) so
/// a single write/read never spans two files and FAT32's 4 GiB limit holds.
public final class FileBackedBlockDevice: BlockDevice {
    public let capacityBytes: Int64
    private let directory: URL
    private let maxFileSize: Int64

    private var writeFD: Int32 = -1
    private var writeFileIndex: Int = -1

    public init(directory: URL, advertisedCapacity: Int64, maxFileSize: Int64 = 1 << 30) {
        self.directory = directory
        self.capacityBytes = advertisedCapacity
        self.maxFileSize = maxFileSize
    }

    deinit {
        if writeFD >= 0 { close(writeFD) }   // never leak the fd
    }

    public func write(_ bytes: [UInt8], at offset: Int64) throws {
        let index = Int(offset / maxFileSize)
        let pos = offset % maxFileSize
        guard pos + Int64(bytes.count) <= maxFileSize else { throw CapacityIOError.misalignedAccess }

        if index != writeFileIndex {
            try finishWriting()
            writeFD = try openFile(index, forWriting: true)
            writeFileIndex = index
        }
        let fd = writeFD

        do {
            try bytes.withUnsafeBytes { raw in
                guard let base = raw.baseAddress else { return }
                var done = 0
                while done < raw.count {
                    let n = pwrite(fd, base.advanced(by: done), raw.count - done, off_t(pos) + off_t(done))
                    let err = errno   // capture immediately, before any other call
                    if n < 0 {
                        if err == EINTR { continue }
                        throw CapacityIOError.writeFailed(errno: err)
                    }
                    if n == 0 { throw CapacityIOError.writeFailed(errno: EIO) }
                    done += n
                }
            }
        } catch {
            // Close the fd on error so it is not left open as the "current" file.
            if writeFD >= 0 { close(writeFD); writeFD = -1; writeFileIndex = -1 }
            throw error
        }
    }

    public func read(count: Int, at offset: Int64) throws -> [UInt8] {
        // Flush+close any open write file first (the write -> read barrier).
        try finishWriting()

        let index = Int(offset / maxFileSize)
        let pos = offset % maxFileSize
        guard pos + Int64(count) <= maxFileSize else { throw CapacityIOError.misalignedAccess }

        let fd = try openFile(index, forWriting: false)
        defer { close(fd) }

        var buffer = [UInt8](repeating: 0, count: count)
        try buffer.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            var done = 0
            while done < count {
                let n = pread(fd, base.advanced(by: done), count - done, off_t(pos) + off_t(done))
                let err = errno
                if n < 0 {
                    if err == EINTR { continue }
                    throw CapacityIOError.readFailed(errno: err)
                }
                if n == 0 { break }   // EOF
                done += n
            }
            // The protocol requires exactly `count` bytes; a short read is an error.
            if done < count { throw CapacityIOError.shortRead }
        }
        return buffer
    }

    /// Flush and close the current write file. Safe to call repeatedly.
    public func finishWriting() throws {
        guard writeFD >= 0 else { return }
        let fd = writeFD
        writeFD = -1
        writeFileIndex = -1

        var syncError: Int32?
        if fcntl(fd, F_FULLFSYNC) == -1 {
            let err = errno
            if err == ENOTSUP || err == EINVAL || err == ENODEV {
                // FAT/exFAT (all SD cards): F_FULLFSYNC unsupported. fsync flushes
                // macOS buffers to the controller; the controller's own cache is
                // not guaranteeable from userspace.
                if fsync(fd) == -1 { syncError = errno }
            } else {
                syncError = err
            }
        }
        if close(fd) == -1, syncError == nil { syncError = errno }
        if let syncError { throw CapacityIOError.syncFailed(errno: syncError) }
    }

    /// Always call when done: closes any open fd and deletes the test files.
    public func cleanup() {
        try? finishWriting()
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: - Internals

    private func fileURL(_ index: Int) -> URL {
        directory.appendingPathComponent(String(format: "part-%05d.bin", index))
    }

    private func openFile(_ index: Int, forWriting: Bool) throws -> Int32 {
        let path = fileURL(index).path
        // O_TRUNC so a reused file from an interrupted run starts clean.
        let flags = forWriting ? (O_WRONLY | O_CREAT | O_TRUNC) : O_RDONLY
        let fd = Darwin.open(path, flags, 0o600)
        guard fd >= 0 else { throw CapacityIOError.openFailed(path: path, errno: errno) }
        if fcntl(fd, F_NOCACHE, 1) == -1 {
            let err = errno
            close(fd)
            throw CapacityIOError.cacheBypassUnavailable(errno: err)
        }
        return fd
    }
}
