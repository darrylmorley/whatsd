import AppKit
import Combine
import SwiftUI
import WhatSDCore
import WhatSDAppKit
import WhatSDPro

/// Shared UI state for the popover: whether the settings panel is showing.
/// Lives outside the views so the right-click menu's "Settings" item and the
/// in-panel gear can both drive it.
@MainActor
final class UIState: ObservableObject {
    @Published var showingSettings = false
}

/// Menu-bar architecture mirroring WhatPort: an NSStatusItem whose single action
/// routes left-click to a popover and right-click (or control-click) to a
/// context menu. The popover hosts the SwiftUI panel.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private let store = CardStore()
    private let uiState = UIState()

    // Pro windows (the capacity test, the upsell) live in their own window, not
    // the transient popover, so a click elsewhere can't dismiss a running test.
    // The app owns windowing; Pro asks for windows via ProWindowRouter. One at a time.
    private var proWindow: NSWindow?
    private var proWindowID: String?
    private var cancellables = Set<AnyCancellable>()

    func applicationWillFinishLaunching(_ notification: Notification) {
        // Accessory before building UI so no dock icon flashes.
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Register Pro contributions before building UI that reads the registry.
        bootstrapPro(registry: .shared)
        runLaunchHooks()
        observeProWindowRouter()

        setUpStatusItem()
        setUpPopover()
    }

    // MARK: - Pro wiring

    private func runLaunchHooks() {
        for hook in ProRegistry.shared.launchHooks {
            Task { await hook() }
        }
    }

    private func observeProWindowRouter() {
        // Router sends on the main actor (from button actions), so these sinks
        // run synchronously on main; no receive(on:) hop, which would only add an
        // open-vs-close ordering hazard.
        ProWindowRouter.shared.openRequests
            .sink { [weak self] request in self?.openProWindow(request) }
            .store(in: &cancellables)

        ProWindowRouter.shared.closeRequests
            .sink { [weak self] in self?.proWindow?.close() }
            .store(in: &cancellables)
    }

    // MARK: - Status item

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "sdcard", accessibilityDescription: "WhatSD")
            image?.isTemplate = true
            button.image = image
            button.action = #selector(statusItemClicked)
            button.target = self
            // One action handles both clicks (see statusItemClicked).
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
    }

    private func setUpPopover() {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 320, height: 360)
        popover.contentViewController = NSHostingController(
            rootView: RootView(store: store, uiState: uiState)
        )
        popover.delegate = self
        self.popover = popover
    }

    // MARK: - Click routing

    @objc private func statusItemClicked() {
        let event = NSApp.currentEvent
        let isRightClick = event?.type == .rightMouseUp
            || (event?.modifierFlags.contains(.control) ?? false)
        if isRightClick {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let popover, let button = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            store.refresh()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func showPopover() {
        guard let popover, let button = statusItem?.button else { return }
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    // Reset to the card list when the popover closes, so a later click opens to
    // the panel, not whatever settings state was last shown.
    func popoverDidClose(_ notification: Notification) {
        uiState.showingSettings = false
    }

    // MARK: - Right-click menu

    private func showContextMenu() {
        guard let statusItem, let button = statusItem.button else { return }
        if let popover, popover.isShown { popover.close() }

        let menu = NSMenu()
        menu.addItem(withTitle: "Settings\u{2026}", action: #selector(openSettings), keyEquivalent: ",").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "WhatSD on GitHub", action: #selector(openGitHub), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit WhatSD", action: #selector(quitApp), keyEquivalent: "q").target = self

        // Attach to pop from the status item, then detach so a plain left-click
        // still toggles the popover.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openSettings() {
        uiState.showingSettings = true
        showPopover()
    }

    @objc private func openGitHub() {
        if let url = URL(string: "https://github.com/darrylmorley/whatsd") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApplication.shared.terminate(nil)
    }

    // MARK: - Pro windows

    private func openProWindow(_ request: ProWindowRequest) {
        // Same window already open: focus it, don't tear it down and restart a
        // running test (that would silently cancel an in-flight capacity test).
        if let window = proWindow, proWindowID == request.id {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        // Build the content BEFORE closing any existing window, so an unknown
        // request id can't drop a live window (and its test) for nothing.
        guard let content = ProRegistry.shared.proWindow(
            id: request.id, card: request.card, volume: request.volume
        ) else { return }

        // Replace a different existing window (closing it releases the old hosted
        // model; its deinit is a backstop, and the Pro view cancels on disappear).
        proWindow?.close()

        let view = content.environment(\.fontScale, FontScaleStore.shared.fontSize)
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = Self.windowTitle(for: request.id)
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false   // we manage the reference ourselves
        window.delegate = self
        window.center()
        proWindow = window
        proWindowID = request.id

        popover?.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private static func windowTitle(for id: String) -> String {
        switch id {
        case "capacity":    return "Verify Capacity"
        case "pro.overview": return "WhatSD Pro"
        default:            return "WhatSD"
        }
    }

    // Closing a Pro window releases its hosted view; the capacity model's deinit
    // cancels any in-flight test, so the app doesn't need to know the test details.
    func windowWillClose(_ notification: Notification) {
        guard (notification.object as? NSWindow) === proWindow else { return }
        proWindow = nil
        proWindowID = nil
    }
}
