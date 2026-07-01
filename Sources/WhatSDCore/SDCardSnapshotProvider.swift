/// The seam between the app and however we read SD cards. WhatCable has the
/// analogous `CableSnapshotProvider`. Implementations live in a backend module
/// (e.g. WhatSDDarwinBackend) so Core stays free of OS imports.
public protocol SDCardSnapshotProvider {
    /// The SD cards currently present, identity filled in as far as the
    /// connection allows. Empty when no card is inserted.
    func snapshot() throws -> [SDCard]
}

public enum SDCardError: Error, Sendable {
    case systemProfilerFailed(status: Int32)
    case parseFailed(String)
}
