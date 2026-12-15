import Foundation
import Combine
import WhatSDCore

/// A request from the Pro layer to open one of its windows. Carries the id
/// (matching a `ProRegistry` proWindow) and the card/volume context.
public struct ProWindowRequest: Sendable {
    public let id: String
    public let card: SDCard?
    public let volume: SDCardVolume?

    public init(id: String, card: SDCard? = nil, volume: SDCardVolume? = nil) {
        self.id = id
        self.card = card
        self.volume = volume
    }
}

/// The seam that lets a Pro view (in WhatSDPro) ask the app (which owns AppKit
/// windowing) to open or close a Pro window, without Pro depending on AppKit.
///
/// These are event streams (PassthroughSubject), not state: an open/close is a
/// one-shot event with no retained "current value", so a late or second
/// subscriber never replays a stale request. Mirrors WhatCable's RefreshSignal
/// intent. Sends happen on the main actor (from SwiftUI button actions), so the
/// app's sinks run synchronously on main.
@MainActor
public final class ProWindowRouter {
    public static let shared = ProWindowRouter()
    private init() {}

    public let openRequests = PassthroughSubject<ProWindowRequest, Never>()
    public let closeRequests = PassthroughSubject<Void, Never>()
    public let frontRequests = PassthroughSubject<Void, Never>()

    public func open(_ id: String, card: SDCard? = nil, volume: SDCardVolume? = nil) {
        openRequests.send(ProWindowRequest(id: id, card: card, volume: volume))
    }

    public func close() {
        closeRequests.send(())
    }

    /// Brings the open Pro window to the front, for example after a macOS
    /// password prompt, which hands focus back to the previous app.
    public func bringToFront() {
        frontRequests.send(())
    }

    /// The test in the open Pro window that must not end silently (the
    /// destructive full-card test). The app asks it before closing the window
    /// or quitting. Weak: the window's hosted view owns the model.
    public weak var activeSession: ProTestSession?

    /// True while Format Card (free) erases a card. Capacity, speed and
    /// full-card tests don't start meanwhile.
    public var isFormatting = false
}

/// A running Pro test the app must not stop without asking. The app owns the
/// alert (AppKit); the session supplies its wording and does the stopping.
@MainActor
public protocol ProTestSession: AnyObject {
    /// True while stopping would need confirmation.
    var isRunning: Bool { get }
    /// Alert title and message shown before stopping.
    var stopWarning: (title: String, message: String) { get }
    /// Stops the test (including any clean-up such as reformatting) and calls
    /// `completion` on the main actor when it is safe to close or quit.
    func stop(completion: @escaping @MainActor () -> Void)
}
