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
