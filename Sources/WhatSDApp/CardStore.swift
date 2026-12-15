import Foundation
import WhatSDCore
import WhatSDDarwinBackend

/// Observable state for the UI: the currently inserted cards. Refreshes are
/// driven by hardware events (card insert/eject, volume mount/unmount) via
/// SDCardEventWatcher, with a slow backstop timer only for free-space drift.
/// Reads happen off the main thread (IOKit + DiskArbitration); results are
/// published on the main actor.
@MainActor
final class CardStore: ObservableObject {
    @Published private(set) var cards: [SDCard] = []
    @Published private(set) var errorMessage: String?
    @Published private(set) var isRefreshing = false

    private var timer: Timer?
    private var watcher: SDCardEventWatcher?
    // Events drive refreshes; this slow poll only covers free-space drift
    // (writing files emits no disk event) and any missed event.
    private let backstopInterval: TimeInterval = 15.0

    init() {
        start()
    }

    /// For rendered previews in tests only: fixed cards, no watching or
    /// polling. The app never calls this.
    init(previewCards: [SDCard]) {
        cards = previewCards
    }

    func start() {
        timer?.invalidate()   // never schedule a second poller

        watcher = SDCardEventWatcher { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        watcher?.start()

        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: backstopInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        Task.detached(priority: .utility) { [weak self] in
            // No system_profiler fallback: this polls, and forking a subprocess
            // every tick while idle would block a concurrency-pool thread.
            let result = Result { try ConnectedSDCardProvider(includeSystemProfilerFallback: false).snapshot() }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isRefreshing = false
                switch result {
                case .success(let cards):
                    self.cards = cards
                    self.errorMessage = nil
                case .failure(let error):
                    self.errorMessage = "\(error)"
                }
            }
        }
    }

    deinit {
        timer?.invalidate()
        watcher?.stop()
    }
}
