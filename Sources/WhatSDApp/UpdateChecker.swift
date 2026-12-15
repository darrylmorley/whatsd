// Self-hosted update checker. Free feature: polls the GitHub releases API for a
// newer WhatSD and surfaces it (banner, alert, optional notification). No
// Pro symbols, so it ships in the public mirror.
import Foundation
import AppKit
import UserNotifications
import os.log
import WhatSDCore

struct AvailableUpdate: Equatable {
    let version: String
    let url: URL
    let downloadURL: URL?
    let notes: String?
}

/// Polls the GitHub releases API for newer versions of WhatSD.
@MainActor
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    /// Settings key: post a notification when a new version is found. Default on
    /// (absent reads as true), so existing users keep getting update notices.
    static let notifyKey = "notifyOnUpdates"

    private nonisolated static let log = Logger(subsystem: AppIdentity.bundleID, category: "updates")
    private static let endpoint = AppIdentity.latestReleaseAPI
    private static let pollInterval: TimeInterval = 6 * 60 * 60 // 6h
    private static let assetName = AppIdentity.zipAssetName

    @Published private(set) var available: AvailableUpdate?
    @Published private(set) var isChecking = false
    @Published private(set) var lastCheck: Date?

    private var timer: Timer?
    /// The last version a notification was posted for, kept across launches so
    /// an ignored update doesn't notify again on every launch.
    private nonisolated static let notifiedVersionKey = "lastNotifiedUpdateVersion"
    /// True while a modal alert is on screen. `runModal()` spins a nested run
    /// loop, so the launch / 6h timer check can complete and try to present a
    /// second alert on top of the first; this guard drops that second one.
    private var isPresentingAlert = false
    /// When a manual "Check for Updates" click arrives while a silent background
    /// check is in flight, set this so the in-flight result surfaces a visible
    /// alert instead of being silently swallowed.
    private var pendingVisibleCheck = false

    private init() {}

    func start() {
        guard timer == nil else { return }
        check(silent: true)
        timer = Timer.scheduledTimer(withTimeInterval: Self.pollInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.check(silent: true) }
        }
    }

    /// Manually trigger a check. When `silent` is false, surfaces an alert for the
    /// "no update" case so the user gets feedback from the menu item.
    func check(silent: Bool) {
        if isChecking {
            // A check is already in flight. If the user explicitly asked for one,
            // upgrade the in-flight result to non-silent so they still get
            // feedback. Multiple manual clicks coalesce into one alert.
            if !silent { pendingVisibleCheck = true }
            return
        }
        isChecking = true
        pendingVisibleCheck = !silent

        var request = URLRequest(url: Self.endpoint)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("WhatSD/\(AppIdentity.version)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 15

        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            // Read the status here: URLResponse isn't Sendable.
            let statusCode = (response as? HTTPURLResponse)?.statusCode
            Task { @MainActor in
                guard let self else { return }
                self.isChecking = false
                self.lastCheck = Date()
                // If a manual click arrived during the in-flight check, this gets
                // surfaced. Reset for the next run.
                let visible = self.pendingVisibleCheck
                self.pendingVisibleCheck = false

                if let error {
                    Self.log.error("Update check failed: \(error.localizedDescription, privacy: .public)")
                    if visible { self.showAlert(title: AlertTitle.checkFailed, message: error.localizedDescription) }
                    return
                }

                // A rate limit (403) or missing repo (404) returns an error body,
                // so say what GitHub actually answered.
                if let statusCode, statusCode != 200 {
                    Self.log.error("Update check got HTTP \(statusCode, privacy: .public)")
                    if visible {
                        self.showAlert(title: AlertTitle.checkFailed,
                                       message: "GitHub answered with HTTP \(statusCode). Try again later.")
                    }
                    return
                }

                // Parsing lives in Core (UpdateRelease) so it can be tested.
                guard let data, let release = UpdateRelease.parse(data, assetName: Self.assetName) else {
                    if visible { self.showAlert(title: AlertTitle.checkFailed, message: "Unexpected response from GitHub.") }
                    return
                }

                if AppIdentity.isNewer(remote: release.version, current: AppIdentity.version) {
                    let update = AvailableUpdate(
                        version: release.version, url: release.pageURL,
                        downloadURL: release.downloadURL, notes: release.notes
                    )
                    self.available = update
                    self.postNotification(update)
                    if visible {
                        // Manual "Check for Updates" click: surface a modal alert
                        // so the user gets the same feedback they get when already
                        // up-to-date, with buttons to install or open the release.
                        self.showUpdateAlert(update)
                    }
                } else {
                    self.available = nil
                    if visible {
                        self.showAlert(
                            title: AlertTitle.upToDate,
                            message: "WhatSD \(AppIdentity.version) is the latest version."
                        )
                    }
                }
            }
        }.resume()
    }

    private func postNotification(_ update: AvailableUpdate) {
        // A bare binary (CLI / `swift run`) has no bundle identity, so
        // UNUserNotificationCenter can't be used; the banner still covers it.
        guard Bundle.main.bundleIdentifier != nil else { return }
        // Default on: an absent key reads as true, matching the Settings toggle's
        // @AppStorage default. Only an explicit `false` suppresses the notice.
        let wantsNotice = (UserDefaults.standard.object(forKey: Self.notifyKey) as? Bool) ?? true
        guard wantsNotice else { return }
        // Stamped only after the notification is actually added (below), so a
        // denied permission or a failed post doesn't silence this version for good.
        guard UserDefaults.standard.string(forKey: Self.notifiedVersionKey) != update.version else { return }

        // Request quietly: a granted prompt or a no-op if already decided. Posting
        // before the grant resolves would drop the request, so post inside. The
        // closure runs off the main thread, so capture only Sendable values (the
        // version strings) and reach the center fresh inside rather than capturing
        // the non-Sendable `UNUserNotificationCenter`.
        let newVersion = update.version
        let currentVersion = AppIdentity.version
        let stampKey = Self.notifiedVersionKey
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "WhatSD \(newVersion) Available"
            content.body = "You're on \(currentVersion). Open WhatSD from the menu bar to update."
            UNUserNotificationCenter.current().add(
                UNNotificationRequest(identifier: "update-\(newVersion)", content: content, trigger: nil)
            ) { error in
                if error == nil { UserDefaults.standard.set(newVersion, forKey: stampKey) }
            }
        }
    }

    /// Alert titles: box titles, so title case (family rule 20).
    enum AlertTitle {
        static let checkFailed = "Couldn\u{2019}t Check for Updates"
        static let upToDate = "You\u{2019}re Up to Date"
        static func available(version: String) -> String { UpdateBanner.title(version: version) }
    }

    private func showAlert(title: String, message: String) {
        guard !isPresentingAlert else { return }
        isPresentingAlert = true
        defer { isPresentingAlert = false }

        // An accessory (LSUIElement) app can't reliably bring a modal alert to the
        // front. Briefly promote to a regular app so the alert takes focus, then
        // restore the accessory policy after dismissal.
        let originalPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.window.level = .floating
        alert.runModal()

        NSApp.setActivationPolicy(originalPolicy)
    }

    private func showUpdateAlert(_ update: AvailableUpdate) {
        guard !isPresentingAlert else { return }
        isPresentingAlert = true
        defer { isPresentingAlert = false }

        let originalPolicy = NSApp.activationPolicy()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        let alert = NSAlert()
        alert.messageText = AlertTitle.available(version: update.version)
        alert.informativeText = "You're on \(AppIdentity.version). Install now, or open the release page to read the notes."
        alert.window.level = .floating
        let hasDownload = update.downloadURL != nil
        if hasDownload {
            alert.addButton(withTitle: "Update")
        }
        alert.addButton(withTitle: "View Release")
        alert.addButton(withTitle: "Later")
        let response = alert.runModal()

        NSApp.setActivationPolicy(originalPolicy)

        if hasDownload && response == .alertFirstButtonReturn {
            Installer.shared.install(update)
        } else if response == (hasDownload ? .alertSecondButtonReturn : .alertFirstButtonReturn) {
            NSWorkspace.shared.open(update.url)
        }
    }

    /// Only accept download URLs from GitHub's release asset CDN.
    ///
    /// The list itself lives in `GitHubReleaseHost` (Core) so it can be tested.
    nonisolated static func isTrustedDownloadURL(_ url: URL) -> Bool {
        GitHubReleaseHost.isTrusted(url)
    }
}
