import SwiftUI
import WhatSDCore

/// The extension-point layer between the free app and the Pro feature target.
///
/// Pro code lives in its own target (WhatSDPro) and is always compiled in; at
/// launch it calls `bootstrapPro(registry:)` to register its contributions here.
/// The free app never references Pro types directly, it just renders whatever
/// registered. The public mirror swaps WhatSDPro for a no-op stub, so a public
/// build registers nothing and ships no Pro features.
///
/// Mirrors WhatCable's PluginRegistry, trimmed to WhatSD's single feature.
@MainActor
public final class ProRegistry {
    public static let shared = ProRegistry()
    private init() {}

    // MARK: Launch hooks (e.g. licence revalidation)

    public private(set) var launchHooks: [() async -> Void] = []
    public func register(launchHook: @escaping () async -> Void) {
        launchHooks.append(launchHook)
    }

    // MARK: Per-card controls (the "Verify capacity" button)

    /// Each builder returns a view for the card, or nil when it has nothing to
    /// contribute (e.g. no testable volume). The app renders the first non-nil.
    /// `@MainActor`-typed because the builders construct SwiftUI views that touch
    /// main-actor singletons; this enforces at the type level what the call sites
    /// already do (rather than relying on 5.9's leniency).
    public private(set) var cardControls: [@MainActor (SDCard) -> AnyView?] = []
    public func register(cardControl: @escaping @MainActor (SDCard) -> AnyView?) {
        cardControls.append(cardControl)
    }

    /// Card controls shown after every other row, Format Card included: the
    /// destructive ones, so they sit at the bottom of the list.
    public private(set) var lastCardControls: [@MainActor (SDCard) -> AnyView?] = []
    public func register(lastCardControl: @escaping @MainActor (SDCard) -> AnyView?) {
        lastCardControls.append(lastCardControl)
    }

    // MARK: Results for a card report

    /// The latest speed and capacity results this Mac has for a card, for a
    /// "Report this card" issue. Supplied by Pro (which keeps the history);
    /// nil in a public build, so reports there carry identity only.
    public private(set) var reportResults: (@MainActor (SDCard) -> (speed: CardReportRow.Speed?,
                                                                   capacity: CardReportRow.CapacityTest))?
    public func register(reportResults: @escaping @MainActor (SDCard) -> (speed: CardReportRow.Speed?,
                                                                          capacity: CardReportRow.CapacityTest)) {
        self.reportResults = reportResults
    }

    // MARK: Printed grades (the card panel's Printed row)

    /// The card's saved printed grades and its Add/Edit control. Nil for a
    /// card that can't hold grades (no stable serial, not in the built-in
    /// slot). Nothing is registered in a public build, so the row there shows
    /// catalogue grades only. Also the one source of saved grades for a
    /// "Report this card" issue.
    public private(set) var printedGrades: (@MainActor (SDCard) -> (saved: PrintedGrades?, edit: AnyView)?)?
    public func register(printedGrades: @escaping @MainActor (SDCard) -> (saved: PrintedGrades?, edit: AnyView)?) {
        self.printedGrades = printedGrades
    }

    /// Posted when a card's saved grades change, so the card panel redraws.
    public static let printedGradesDidChange = Notification.Name("WhatSD.printedGradesDidChange")

    // MARK: Card formatted (Format Card is free; Pro keeps the history)

    /// Called after Format Card erases a card, with the file system and the
    /// new volume name. Pro records it in the card's history; nothing is
    /// registered in a public build.
    public private(set) var cardFormatted: [@MainActor (SDCard, FormatFileSystem, String) -> Void] = []
    public func register(cardFormatted handler: @escaping @MainActor (SDCard, FormatFileSystem, String) -> Void) {
        cardFormatted.append(handler)
    }

    // MARK: Menu items and Settings sections

    /// Items shown in the status item's right-click menu after "Settings…".
    public private(set) var menuItems: [ProMenuItem] = []
    public func register(menuItem: ProMenuItem) {
        menuItems.append(menuItem)
    }

    /// Sections shown last in the popover's Settings panel.
    public private(set) var settingsSections: [@MainActor () -> AnyView] = []
    public func register(settingsSection: @escaping @MainActor () -> AnyView) {
        settingsSections.append(settingsSection)
    }

    // MARK: Pro windows

    /// Full-surface Pro windows keyed by id, built with an optional card/volume
    /// context. The app owns windowing (see ProWindowRouter); Pro only supplies
    /// the content.
    public typealias ProWindowBuilder = @MainActor (SDCard?, SDCardVolume?) -> AnyView
    public private(set) var proWindowBuilders: [String: ProWindowBuilder] = [:]
    public func register(proWindow id: String, builder: @escaping ProWindowBuilder) {
        if proWindowBuilders[id] != nil {
            assertionFailure("ProRegistry: pro window '\(id)' is already registered")
        }
        proWindowBuilders[id] = builder
    }

    public func proWindow(id: String, card: SDCard?, volume: SDCardVolume?) -> AnyView? {
        proWindowBuilders[id].map { $0(card, volume) }
    }
}

/// A right-click menu item contributed by Pro.
public struct ProMenuItem {
    public let title: String
    public let action: @MainActor () -> Void

    public init(title: String, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.action = action
    }
}
