import WhatSDCore

/// The one provider the app and CLI should use: built-in slot via IOKit (rich),
/// plus USB readers via DiskArbitration (degraded), optionally falling back to
/// system_profiler if nothing else found a card.
///
/// The live app disables the system_profiler fallback: it polls on a timer, and
/// forking a subprocess every tick while idle (no card) wastes CPU and blocks a
/// concurrency-pool thread on `waitUntilExit`. The CLI is one-shot, so it keeps
/// the fallback.
public struct ConnectedSDCardProvider: SDCardSnapshotProvider {
    private let includeSystemProfilerFallback: Bool

    public init(includeSystemProfilerFallback: Bool = true) {
        self.includeSystemProfilerFallback = includeSystemProfilerFallback
    }

    public func snapshot() throws -> [SDCard] {
        var cards: [SDCard] = []
        var firstError: Error?

        func run(_ provider: SDCardSnapshotProvider) {
            do {
                cards += try provider.snapshot()
            } catch {
                if firstError == nil { firstError = error }
            }
        }

        run(IOKitSDCardProvider())
        run(USBCardReaderProvider())
        if cards.isEmpty, includeSystemProfilerFallback {
            run(SystemProfilerSDCardProvider())
        }

        // An empty result with an error means a backend genuinely failed (not
        // "no card"); surface it instead of silently reporting no card.
        if cards.isEmpty, let firstError {
            throw firstError
        }
        return cards
    }
}
