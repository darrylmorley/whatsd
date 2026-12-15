import Foundation
import Combine
import WhatSDCore

/// Asks the app to open the free Card Catalogue window, optionally at one
/// model. Separate from `ProWindowRouter`: that window belongs to Pro tests,
/// and a running full-card test must never be replaced by the catalogue.
@MainActor
public final class CatalogueRouter {
    public static let shared = CatalogueRouter()
    private init() {}

    public let openRequests = PassthroughSubject<CardModelFingerprint?, Never>()

    public func open(selecting model: CardModelFingerprint? = nil) {
        openRequests.send(model)
    }
}
