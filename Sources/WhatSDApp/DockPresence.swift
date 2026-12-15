import AppKit

/// WhatSD is a menu-bar app (accessory), so its windows can't be reached with
/// Cmd-Tab. While any pop-out window is open it becomes a regular app (Cmd-Tab
/// and a Dock icon), and goes back to accessory when the last one closes.
/// Watches every window, so a new kind of window needs no extra wiring.
@MainActor
final class DockPresence {
    static let shared = DockPresence()
    private var observers: [NSObjectProtocol] = []

    /// A window counts if it is a visible or minimized, titled, ordinary
    /// window: not the popover, not an alert or other panel. A minimized one
    /// counts so its Dock tile stays, the only way back to it.
    struct WindowInfo: Equatable {
        var isVisible: Bool
        var isTitled: Bool
        var isPanel: Bool
        var isMiniaturized = false
    }

    static func wantsRegular(_ windows: [WindowInfo]) -> Bool {
        windows.contains { ($0.isVisible || $0.isMiniaturized) && $0.isTitled && !$0.isPanel }
    }

    func start() {
        let center = NotificationCenter.default
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
                     NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                // After a close the window is still visible: look on the next turn.
                DispatchQueue.main.async { MainActor.assumeIsolated { DockPresence.shared.update() } }
            })
        }
    }

    func update() {
        // A modal alert (UpdateChecker) sets the policy itself and restores it.
        guard NSApp.modalWindow == nil else { return }
        let infos = NSApp.windows.map {
            WindowInfo(isVisible: $0.isVisible, isTitled: $0.styleMask.contains(.titled),
                       isPanel: $0 is NSPanel, isMiniaturized: $0.isMiniaturized)
        }
        let wanted: NSApplication.ActivationPolicy = Self.wantsRegular(infos) ? .regular : .accessory
        guard NSApp.activationPolicy() != wanted else { return }
        NSApp.setActivationPolicy(wanted)
        // Going regular can leave the app behind others; keep the window in front.
        if wanted == .regular { NSApp.activate(ignoringOtherApps: true) }
    }
}
