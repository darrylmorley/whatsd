import SwiftUI

/// Menu-bar app entry point. The UI lives in an NSStatusItem popover driven by
/// AppDelegate (see AppDelegate.swift). SwiftUI's `App` is kept to host the
/// delegate and supply the main menu, whose Edit items make Cmd-C/V work in
/// text fields. `App` needs one scene, so it gets an unused `Settings` scene.
///
/// Built with the macOS 27 SDK, that scene opens a blank "WhatSD Settings"
/// window at launch (on macOS 26 as well as 27), so on macOS 15+ it is
/// suppressed. The modifier needs macOS 15 and a scene body can't branch on
/// `#available`, hence two `App` types chosen here. Ported from WhatBattery
/// (DAR-502).
///
/// Don't swap the placeholder for a hidden `MenuBarExtra`: SwiftUI still
/// creates a status item for it, saved as hidden under `Item-0`, which pushes
/// the real icon to `Item-1` (losing its saved position).
@main
enum WhatSDMain {
    static func main() {
        if #available(macOS 15, *) {
            WhatSDLaunchSuppressedApp.main()
        } else {
            WhatSDApp.main()
        }
    }
}

@available(macOS 15, *)
struct WhatSDLaunchSuppressedApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
            .defaultLaunchBehavior(.suppressed)
            .commands { SettingsCommand(appDelegate: appDelegate) }
    }
}

struct WhatSDApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings { EmptyView() }
            .commands { SettingsCommand(appDelegate: appDelegate) }
    }
}

/// Cmd-, (the app menu's Settings item) would otherwise open the empty
/// placeholder scene as a blank window. Send it to the real settings in the
/// popover instead.
struct SettingsCommand: Commands {
    let appDelegate: AppDelegate

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            Button("Settings\u{2026}") { appDelegate.openSettings() }
                .keyboardShortcut(",")
        }
    }
}
