import SwiftUI
import AppKit
import WhatSDCore
import WhatSDAppKit

/// The "update available" banner at the top of the popover's card list.
/// Ported from WhatBattery, stacked vertically for the 360 pt popover. Tracks
/// the installer's state through download, verify and install. Free feature.
struct UpdateBanner: View {
    let update: AvailableUpdate
    @ObservedObject private var installer = Installer.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                WSTile(systemImage: "arrow.down.circle.fill", tone: .info)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.title(version: update.version)).styledFont(TypeRole.title)
                    statusLine
                        .styledFont(TypeRole.detail)
                        .foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            actionButtons
        }
        // The guide's blue information tint, not Color.accentColor: the accent
        // follows the user's system colour, so a red or graphite accent made
        // this "there's a new version" banner read as an alert.
        .wsTinted(.info, padding: 14, radius: 16)
    }

    /// The banner's bold title line.
    static func title(version: String) -> String {
        "WhatSD \(version) Is Available"
    }

    @ViewBuilder
    private var statusLine: some View {
        switch installer.state {
        case .idle:
            Text("You\u{2019}re on \(AppIdentity.version)")
        case .downloading:
            Text("Downloading\u{2026}")
        case .verifying:
            Text("Verifying Signature\u{2026}")
        case .installing:
            Text("Installing, WhatSD will relaunch")
        case .failed(let message):
            Text("Install failed: \(message)").foregroundStyle(Palette.red)
        case .blocked(let message), .busy(let message):
            Text(message).foregroundStyle(Palette.orange)
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch installer.state {
        case .idle, .failed, .busy:
            // `.busy` keeps Install so the user can retry once the test is closed.
            HStack(spacing: 6) {
                viewReleaseButton
                if update.downloadURL != nil {
                    Button("Install Update") {
                        Installer.shared.install(update)
                    }
                    .buttonStyle(.ws(.primary))
                }
            }
        case .blocked:
            // Self-update can't run here; only offer the manual download path.
            viewReleaseButton
        case .downloading, .verifying, .installing:
            ProgressView().controlSize(.small)
        }
    }

    private var viewReleaseButton: some View {
        Button("View Release") {
            NSWorkspace.shared.open(update.url)
        }
        .buttonStyle(.ws)
    }
}
