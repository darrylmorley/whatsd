import SwiftUI

/// Menu-bar app entry point. The UI lives in an NSStatusItem popover driven by
/// AppDelegate (see AppDelegate.swift); the Settings scene is required by SwiftUI
/// but unused.
@main
struct WhatSDApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
    }
}
