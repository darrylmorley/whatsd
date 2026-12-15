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
    /// Visible height of the screen the menu-bar icon is on, set each time
    /// the popover opens (the popover caps its height to it).
    @Published var screenHeight: CGFloat?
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
    private var proWindowCardID: String?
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
        DockPresence.shared.start()

        setUpStatusItem()
        setUpPopover()
        startUpdates()
    }

    // MARK: - Updates

    /// Card tests run only in these Pro windows, and closing one cancels its
    /// test. Installing an update quits the app, so it waits while one is open.
    static let testWindowIDs: Set<String> = ["capacity", "speed", "fullcard"]

    private func startUpdates() {
        Installer.shared.isBusy = { [weak self] in
            guard let id = self?.proWindowID else { return false }
            return Self.testWindowIDs.contains(id)
        }
        UpdateChecker.shared.start()
    }

    @objc private func checkForUpdates() {
        UpdateChecker.shared.check(silent: false)
    }

    // MARK: - Pro wiring

    private func runLaunchHooks() {
        for hook in ProRegistry.shared.launchHooks {
            Task { await hook() }
        }
    }

    func observeProWindowRouter() {
        // Router sends on the main actor (from button actions), so these sinks
        // run synchronously on main; no receive(on:) hop, which would only add an
        // open-vs-close ordering hazard.
        ProWindowRouter.shared.openRequests
            .sink { [weak self] request in self?.openProWindow(request) }
            .store(in: &cancellables)

        ProWindowRouter.shared.closeRequests
            // performClose, not close: it asks windowShouldClose, so a running
            // test is always confirmed before its window goes.
            .sink { [weak self] in self?.proWindow?.performClose(nil) }
            .store(in: &cancellables)

        ProWindowRouter.shared.frontRequests
            .sink { [weak self] in
                guard let window = self?.proWindow, window.isVisible else { return }
                NSApp.activate(ignoringOtherApps: true)
                window.makeKeyAndOrderFront(nil)
            }
            .store(in: &cancellables)

        CatalogueRouter.shared.openRequests
            .sink { [weak self] model in self?.openCatalogue(selecting: model) }
            .store(in: &cancellables)
        FormatCardRouter.shared.openRequests
            .sink { [weak self] card in self?.openFormatWindow(for: card) }
            .store(in: &cancellables)
    }

    // MARK: - Card catalogue (free)

    /// Its own window, never the Pro window (a running test owns that).
    private var catalogueWindow: NSWindow?

    private func openCatalogue(selecting model: CardModelFingerprint?) {
        popover?.performClose(nil)
        let view = CatalogueView(catalogue: .shared, initialSelection: model)
            .environment(\.fontScale, FontScaleStore.shared.fontSize)
        if let window = catalogueWindow {
            // Replacing the content resizes the window; keep the user's frame.
            let frame = window.frame
            window.contentViewController = NSHostingController(rootView: view)
            window.setFrame(frame, display: true)
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Card Catalogue"
        window.styleMask = [.titled, .closable, .resizable]
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 640, height: 440))
        window.center()
        catalogueWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func openCatalogueFromMenu() {
        openCatalogue(selecting: nil)
    }

    // MARK: - Format Card (free)

    /// Its own window, never the Pro window (a running test owns that).
    private let formatSlot = FormatWindowSlot()
    private var formatWindow: NSWindow? {
        get { formatSlot.window }
        set { formatSlot.window = newValue }
    }
    private var formatModel: FormatCardModel? {
        get { formatSlot.model }
        set { formatSlot.model = newValue }
    }

    /// True while an erase runs: the window can't close and the app can't
    /// quit until diskutil finishes.
    private var isFormatting: Bool { formatModel?.phase == .formatting }

    /// The Format Card window. It takes its height from the content, rounded
    /// up to a whole point, and again after each change (`changes`): each
    /// phase is a different height, and warning lines come and go.
    ///
    /// It doesn't follow the content's preferred size: that adds a
    /// constraint the half-point content height never satisfies, so every
    /// layout pass resized the window until AppKit aborted (live crash,
    /// 7 Dec).
    static func makeFormatWindow<Content: View, Changes: Publisher>(_ view: Content, changes: Changes) -> NSWindow
        where Changes.Failure == Never {
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = []
        let window = FormatWindow(contentViewController: hosting)
        window.title = "Format Card"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        let fit = { [weak window, weak hosting] in
            guard let window, let hosting else { return }
            hosting.view.layoutSubtreeIfNeeded()   // apply the change before measuring
            let size = hosting.sizeThatFits(in: CGSize(width: 420, height: 10_000))
            window.setContentHeightKeepingTop(ceil(size.height), width: ceil(size.width))
        }
        fit()
        // objectWillChange fires before the change: measure on the next turn.
        window.changesObserver = changes.receive(on: RunLoop.main).sink { _ in fit() }
        return window
    }

    private func openFormatWindow(for card: SDCard) {
        popover?.performClose(nil)
        if isFormatting, let window = formatWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            NSSound.beep()
            return
        }
        formatWindow?.close()
        // The model reads the disk fresh now; the erase reads it again.
        let model = FormatCardModel.live(clicked: card) { [weak self] formattedCard, fileSystem, volumeName in
            for handler in ProRegistry.shared.cardFormatted { handler(formattedCard, fileSystem, volumeName) }
            self?.store.refresh()
        }
        let view = FormatCardView(model: model, close: { [weak self] in self?.formatWindow?.close() })
            .environment(\.fontScale, FontScaleStore.shared.fontSize)
        let window = Self.makeFormatWindow(view, changes: model.objectWillChange)
        window.delegate = self
        window.center()
        formatWindow = window
        formatModel = model
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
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
        let popover = Self.makePopover(rootView: RootView(store: store, uiState: uiState))
        popover.delegate = self
        self.popover = popover
    }

    /// The popover takes its size from the SwiftUI content before it shows.
    /// A placeholder contentSize that the content then resizes after showing
    /// keeps the popover's bottom edge on SDK 26+, so a taller card list
    /// pushed the popover up past the menu bar.
    static func makePopover<Content: View>(rootView: Content) -> NSPopover {
        let popover = NSPopover()
        popover.behavior = .transient
        let hosting = NSHostingController(rootView: rootView)
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting
        return popover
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
            uiState.screenHeight = button.window?.screen?.visibleFrame.height ?? uiState.screenHeight
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func showPopover() {
        guard let popover, let button = statusItem?.button else { return }
        if !popover.isShown {
            uiState.screenHeight = button.window?.screen?.visibleFrame.height ?? uiState.screenHeight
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

    /// The right-click menu. Pro items (Licence…) follow "Settings…".
    func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Settings\u{2026}", action: #selector(openSettings), keyEquivalent: ",").target = self
        for item in ProRegistry.shared.menuItems {
            let target = MenuActionTarget(item.action)
            let menuItem = NSMenuItem(title: item.title, action: #selector(MenuActionTarget.run), keyEquivalent: "")
            menuItem.target = target
            menuItem.representedObject = target   // NSMenuItem.target is weak
            menu.addItem(menuItem)
        }
        menu.addItem(withTitle: "Card Catalogue\u{2026}", action: #selector(openCatalogueFromMenu), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Check for Updates\u{2026}", action: #selector(checkForUpdates), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "WhatSD on GitHub", action: #selector(openGitHub), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit WhatSD", action: #selector(quitApp), keyEquivalent: "q").target = self
        return menu
    }

    private func showContextMenu() {
        guard let statusItem, let button = statusItem.button else { return }
        if let popover, popover.isShown { popover.close() }

        let menu = makeContextMenu()

        // Attach to pop from the status item, then detach so a plain left-click
        // still toggles the popover.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc func openSettings() {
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

    /// The Licence window has its own slot, so it can sit next to a running
    /// test or an open report instead of replacing it.
    private(set) var licenceWindow: NSWindow?

    private func openLicenceWindow() {
        popover?.performClose(nil)
        guard let content = ProRegistry.shared.proWindow(id: "licence", card: nil, volume: nil) else { return }
        let view = AnyView(content.environment(\.fontScale, FontScaleStore.shared.fontSize))
        if let window = licenceWindow {
            // A closed window gets fresh content so the view refreshes on
            // reopen; a visible one keeps its state but takes the current
            // Text Size.
            if !window.isVisible {
                window.contentViewController = NSHostingController(rootView: view)
            } else if let host = window.contentViewController as? NSHostingController<AnyView> {
                host.rootView = view
            }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = Self.windowTitle(for: "licence")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        licenceWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func openProWindow(_ request: ProWindowRequest) {
        if request.id == "licence" {
            openLicenceWindow()
            return
        }
        // No test window while a card is being formatted.
        if isFormatting, Self.testWindowIDs.contains(request.id), let window = formatWindow {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            NSSound.beep()
            return
        }
        // A running test must not be replaced (closing its window would stop
        // it without asking): bring it forward instead.
        if let session = ProWindowRouter.shared.activeSession, session.isRunning,
           let window = proWindow, request.id != proWindowID {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            NSSound.beep()
            return
        }
        // Same window already open: focus it, don't tear it down and restart a
        // running test (that would silently cancel an in-flight capacity test).
        // The report and history windows hold no running work, so a request
        // for a different card rebuilds them rather than focusing one for the
        // wrong card. Test windows keep the focus-only rule.
        let sameCard = proWindowCardID == request.card?.id
        let rebuildsForAnotherCard: Set<String> = ["report", "history", "grades"]
        if let window = proWindow, proWindowID == request.id,
           sameCard || !rebuildsForAnotherCard.contains(request.id) {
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
        proWindowCardID = request.card?.id

        popover?.performClose(nil)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    static func windowTitle(for id: String) -> String {
        switch id {
        case "capacity":    return "Verify Capacity"
        case "speed":       return "Speed Test"
        case "report":      return "Verification Report"
        case "history":     return "Card History"
        case "grades":      return "Printed Grades"
        case "fullcard":    return "Full-Card Test"
        case "pro.overview": return "WhatSD Pro"
        case "licence":     return "WhatSD Pro Licence"
        default:            return "WhatSD"
        }
    }

    /// A running test asks before its window closes.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === formatWindow {
            if isFormatting { NSSound.beep(); return false }
            return true
        }
        guard sender === proWindow, let session = ProWindowRouter.shared.activeSession,
              session.isRunning else { return true }
        // Already stopping after an earlier confirm: wait, don't ask again.
        guard !stoppingForClose else { NSSound.beep(); return false }
        guard confirmStop(session) else { return false }
        stoppingForClose = true
        session.stop { [weak self, weak sender] in
            self?.stoppingForClose = false
            sender?.close()
        }
        return false
    }

    /// True between a confirmed Stop and the test actually stopping.
    private var stoppingForClose = false

    /// Quitting during a test asks, stops it (cleaning up its files), then
    /// quits. Covers the footer Quit and the right-click Quit, which both go
    /// through NSApplication.terminate.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // An erase in progress can't be stopped safely: say so and wait.
        if isFormatting {
            formatWindow?.makeKeyAndOrderFront(nil)
            let alert = NSAlert()
            alert.messageText = "A Card Is Being Formatted"
            alert.informativeText = "Wait for the format to finish, then quit. Stopping it now could leave the card unreadable."
            alert.addButton(withTitle: "OK")
            alert.runModal()
            // Stay open even if the format finished meanwhile, so its result
            // is seen; the user quits again after.
            return .terminateCancel
        }
        guard let session = ProWindowRouter.shared.activeSession, session.isRunning else { return .terminateNow }
        // Already confirmed through the window's close button: don't ask twice.
        guard stoppingForClose || confirmStop(session) else { return .terminateCancel }
        session.stop { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    private func confirmStop(_ session: ProTestSession) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = session.stopWarning.title
        alert.informativeText = session.stopWarning.message
        alert.addButton(withTitle: "Keep Testing")
        alert.addButton(withTitle: "Stop Test")
        alert.buttons[1].hasDestructiveAction = true
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    // Closing a Pro window releases its hosted view. A running test was
    // already confirmed and stopped in windowShouldClose; the model's deinit
    // cancel is only a backstop.
    func windowWillClose(_ notification: Notification) {
        formatSlot.closed(notification.object as? NSWindow)
        guard (notification.object as? NSWindow) === proWindow else { return }
        stoppingForClose = false
        proWindow = nil
        proWindowID = nil
        proWindowCardID = nil
    }
}

/// The Format Card window: holds the observer that refits it to its content.
final class FormatWindow: NSWindow {
    var changesObserver: AnyCancellable?

    /// Sets the content size, keeping the window's top edge where it is.
    /// Does nothing when the size is unchanged.
    func setContentHeightKeepingTop(_ height: CGFloat, width: CGFloat) {
        let current = contentRect(forFrameRect: frame)
        guard current.height != height || current.width != width else { return }
        var content = current
        content.size = CGSize(width: width, height: height)
        content.origin.y = current.maxY - height
        setFrame(frameRect(forContentRect: content), display: isVisible)
    }
}

/// The open Format Card window and its model. Both go when it closes, so a
/// closed window's model (and its card read) isn't kept alive, unless an
/// erase is running.
@MainActor
final class FormatWindowSlot {
    var window: NSWindow?
    var model: FormatCardModel?

    func closed(_ closing: NSWindow?) {
        // An erase in progress keeps its model, so quitting stays blocked.
        guard let closing, closing === window, model?.phase != .formatting else { return }
        (window as? FormatWindow)?.changesObserver = nil
        window = nil
        model = nil
    }
}

/// Holds a Pro menu item's closure for NSMenuItem's target/action.
private final class MenuActionTarget: NSObject {
    let action: @MainActor () -> Void
    init(_ action: @escaping @MainActor () -> Void) { self.action = action }
    @MainActor @objc func run() { action() }
}
