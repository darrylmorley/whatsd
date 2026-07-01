import SwiftUI
import WhatSDCore
import WhatSDAppKit

// Styled to match the "What" family look (WhatPort): 320pt fixed width,
// spacing-0 VStack with Divider rails, .thickMaterial panel, neutral section
// cards, Capsule status badges, plain secondary footer buttons, and the shared
// .scaledFont() font-size system driven by the Settings slider.
struct ContentView: View {
    @ObservedObject var store: CardStore
    @ObservedObject var uiState: UIState
    @ObservedObject private var fontScale = FontScaleStore.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            // No ScrollView: the NSPopover sizes to this content; a greedy
            // ScrollView would collapse to ~0 height.
            if uiState.showingSettings {
                settingsView
            } else {
                cardList
            }
            Divider()
            footer
        }
        .frame(width: 320)
        .background(.thickMaterial)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: uiState.showingSettings ? "gearshape" : "sdcard")
            Text(uiState.showingSettings ? "Settings" : "WhatSD").scaledFont(.headline)
            Spacer()
            if !uiState.showingSettings && store.isRefreshing {
                ProgressView().controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var cardList: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let error = store.errorMessage {
                Label(error, systemImage: "exclamationmark.octagon")
                    .scaledFont(.subheadline)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if store.cards.isEmpty {
                emptyState
            } else {
                ForEach(store.cards) { card in
                    CardView(card: card)
                }
            }
        }
        .padding(16)
    }

    private var emptyState: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray").foregroundStyle(.secondary)
            Text("No SD card inserted.").scaledFont(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
    }

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Text size").scaledFont(.subheadline, weight: .semibold)
            HStack(spacing: 10) {
                Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
                Slider(value: $fontScale.fontSize, in: FontScaleStore.range)
                Image(systemName: "textformat.size.larger").foregroundStyle(.secondary)
            }
            Text("\(Int((fontScale.fontSize * 100).rounded()))%")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .padding(16)
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            Spacer()
            if !uiState.showingSettings {
                Button { store.refresh() } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Refresh")
            }
            Button { withAnimation(.easeInOut(duration: 0.15)) { uiState.showingSettings.toggle() } } label: {
                Image(systemName: uiState.showingSettings ? "chevron.left" : "gearshape")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help(uiState.showingSettings ? "Back" : "Settings")
        }
        .scaledFont(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

/// A single card's detail panel, styled as a neutral section card.
struct CardView: View {
    let card: SDCard
    private let assessment: CounterfeitAssessment

    init(card: SDCard) {
        self.card = card
        self.assessment = assessCounterfeit(card)   // compute once per card
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(card.productName ?? "Unknown card").scaledFont(.headline)
                Spacer(minLength: 8)
                VerdictBadge(verdict: assessment.verdict)
            }

            VStack(alignment: .leading, spacing: 7) {
                row("Manufacturer", card.manufacturerDisplay)
                row("Capacity", card.capacityInBytes.map(formatCapacity))
                row("Speed class", card.printedSpeedClass)
                row("Link", card.link?.summary)
                row("Made", card.manufactureDate)
                row("Serial", card.serialNumber, monospaced: true)
                row("Connection", connectionLabel)
            }

            if !assessment.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(assessment.reasons, id: \.self) { reason in
                        Label(reason, systemImage: "exclamationmark.triangle")
                            .scaledFont(.subheadline)
                            .foregroundStyle(.orange)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

            if !card.volumes.isEmpty {
                Divider()
                ForEach(card.volumes) { volume in
                    VolumeRow(volume: volume)
                }
            }

            // Pro contributions (e.g. the "Verify capacity" button). Empty in a
            // public build, where WhatSDPro is a no-op stub that registers nothing.
            ForEach(Array(ProRegistry.shared.cardControls.enumerated()), id: \.offset) { _, build in
                if let control = build(card) {
                    control
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    private var connectionLabel: String {
        switch card.connection {
        case .builtIn: return "Built-in slot"
        // Volumes are still shown for a USB card; it's the card's CID registers
        // (manufacturer, serial, OEM ID) that the reader hides.
        case .usb: return "USB reader (card registers hidden)"
        case .unknown: return "Unknown"
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String?, monospaced: Bool = false) -> some View {
        if let value, !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label)
                    .scaledFont(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 96, alignment: .leading)
                Text(value)
                    .scaledFont(.subheadline, monospaced: monospaced)
                    .textSelection(.enabled)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct VolumeRow: View {
    let volume: SDCardVolume

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "externaldrive.fill")
                .scaledFont(.subheadline)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(volume.name ?? "Untitled").scaledFont(.subheadline)
                Text(subtitle).scaledFont(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let fs = volume.fileSystem { parts.append(fs) }
        if let free = volume.freeSpaceInBytes, let size = volume.sizeInBytes {
            parts.append("\(formatCapacity(free)) free of \(formatCapacity(size))")
        }
        return parts.joined(separator: " • ")
    }
}

/// Family-signature status badge: Capsule with a 12%-tint background and
/// full-opacity text/icon in the same color.
struct VerdictBadge: View {
    let verdict: CounterfeitVerdict

    var body: some View {
        Label(text, systemImage: icon)
            .scaledFont(.caption, weight: .semibold)
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }

    private var text: String {
        switch verdict {
        case .genuine: return "Genuine"
        case .suspect: return "Suspect"
        case .unknown: return "Unverified"
        }
    }

    private var icon: String {
        switch verdict {
        case .genuine: return "checkmark.seal.fill"
        case .suspect: return "exclamationmark.triangle.fill"
        case .unknown: return "questionmark.circle.fill"
        }
    }

    private var color: Color {
        switch verdict {
        case .genuine: return .green
        case .suspect: return .orange
        case .unknown: return .secondary
        }
    }
}
