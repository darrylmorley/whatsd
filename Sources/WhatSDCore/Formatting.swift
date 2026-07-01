import Foundation

/// Format a byte count for display, e.g. 123660664832 -> "123.66 GB".
/// Shared by the CLI and the app so capacity reads identically in both.
public func formatCapacity(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .decimal
    return formatter.string(fromByteCount: bytes)
}
