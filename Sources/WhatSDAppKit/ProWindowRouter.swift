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

    public func open(_ id: String, card: SDCard? = nil, volume: SDCardVolume? = nil) {
        openRequests.send(ProWindowRequest(id: id, card: card, volume: volume))
    }

    public func close() {
        closeRequests.send(())
    }
}
