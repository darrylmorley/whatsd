import SwiftUI
import WhatSDCore
import WhatSDAppKit

// The menu-bar popover, in the WhatX style (Style.swift, from the design
// canvas's Option A): a header with the app tile and an icon-button capsule,
// one card per SD card, and a footer. Sizes use the shared text scale, so the
// Settings slider still resizes everything.
struct ContentView: View {
    /// The popover width shared by the WhatX family.
    static let width: CGFloat = 360
    /// Gap kept between the popover and the bottom of the screen's visible
    /// area (visibleFrame already excludes the menu bar and Dock).
    static let screenMargin: CGFloat = 40
    static func maxHeight(screenHeight: CGFloat) -> CGFloat { screenHeight - screenMargin }


    @ObservedObject var store: CardStore
    @ObservedObject var uiState: UIState
    @ObservedObject private var fontScale = FontScaleStore.shared
    @ObservedObject private var updates = UpdateChecker.shared
    @AppStorage(UpdateChecker.notifyKey) private var notifyOnUpdates = true
    @ObservedObject private var launchAtLogin = LaunchAtLogin.shared

    /// The middle (cards or Settings) sizes to its content, like the popover
    /// always has. When header + middle + footer would pass the screen cap,
    /// ViewThatFits switches to a scrolling middle of the remaining height.
    /// (A bare ScrollView would collapse to ~0 height in a popover.)
    /// (ViewThatFits builds the middle twice; nothing in it keeps state that
    /// matters if the switch recreates it: a redraw counter, an onAppear refresh.)
    ///
    /// Header and footer height at the default Text Size, scaled with it
    /// (measured 115 pt at 100%, 129 pt at 150%).
    static let chromeAllowance: CGFloat = 120

    static func middleCap(screenHeight: CGFloat, textScale: CGFloat) -> CGFloat {
        max(80, maxHeight(screenHeight: screenHeight) - chromeAllowance * max(1, textScale))
    }

    private var middleCap: CGFloat {
        Self.middleCap(screenHeight: uiState.screenHeight ?? NSScreen.main?.visibleFrame.height ?? 800,
                       textScale: CGFloat(fontScale.fontSize))
    }

    @ViewBuilder private var middle: some View {
        if uiState.showingSettings {
            settingsView
        } else {
            cardList
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            CappedProposal(cap: middleCap) {
                ViewThatFits(in: .vertical) {
                    middle
                    ScrollView(.vertical) { middle }
                        .frame(height: middleCap)
                }
            }
            footer
        }
        .frame(width: Self.width)
        .foregroundStyle(Palette.text)
        .wsPopoverSurface()
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 11) {
            Image(systemName: uiState.showingSettings ? "gearshape.fill" : "sdcard.fill")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(LinearGradient(colors: [Color(red: 0x3a / 255, green: 0x3a / 255, blue: 0x40 / 255),
                                                    Color(red: 0x1c / 255, green: 0x1c / 255, blue: 0x20 / 255)],
                                           startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.25), lineWidth: 0.5))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(uiState.showingSettings ? "Settings" : "WhatSD").styledFont(TypeRole.title)
                Text(subtitle).styledFont(TypeRole.detail).foregroundStyle(Palette.text2)
            }
            Spacer(minLength: 8)
            WSIconGroup {
                if !uiState.showingSettings {
                    Button { store.refresh() } label: {
                        if store.isRefreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.wsIcon)
                    .help("Refresh")
                    .accessibilityLabel("Refresh")
                }
                Button { withAnimation(.easeInOut(duration: 0.15)) { uiState.showingSettings.toggle() } } label: {
                    Image(systemName: uiState.showingSettings ? "chevron.left" : "gearshape")
                }
                .buttonStyle(.wsIcon)
                .help(uiState.showingSettings ? "Back" : "Settings")
                .accessibilityLabel(uiState.showingSettings ? "Back" : "Settings")
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    private var subtitle: String {
        if uiState.showingSettings { return "WhatSD \(AppIdentity.version)" }
        return Self.cardCountLine(store.cards.count)
    }

    static func cardCountLine(_ count: Int) -> String {
        switch count {
        case 0: return "No SD Card Inserted"
        case 1: return "1 Card Inserted"
        default: return "\(count) Cards Inserted"
        }
    }

    // MARK: - Cards

    private var cardList: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let update = updates.available {
                UpdateBanner(update: update)
            }
            if let error = store.errorMessage {
                WSInfoLine(error, systemImage: "exclamationmark.octagon.fill", tone: .danger, textTone: .danger)
                    .wsTinted(.danger)
            }
            if store.cards.isEmpty {
                emptyState
            } else {
                ForEach(store.cards) { card in
                    CardView(card: card)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 2)
        .padding(.bottom, 8)   // the footer card follows, 8 pt apart like the cards
    }

    private var emptyState: some View {
        HStack(spacing: 12) {
            WSTile(systemImage: "sdcard", tone: .neutral)
            VStack(alignment: .leading, spacing: 1) {
                Text("No SD Card Inserted").styledFont(TypeRole.heading)
                Text("Insert a card to see what it really is.").styledFont(TypeRole.body)
                    .foregroundStyle(Palette.text2)
            }
        }
        .wsCard()
    }

    // MARK: - Settings

    private var settingsView: some View {
        VStack(alignment: .leading, spacing: 16) {
            WSGroup("General") {
                WSGroupRow("Launch at Login", detail: launchAtLoginNote, first: true) {
                    Toggle("Launch at Login", isOn: Binding(
                        get: { launchAtLogin.isEnabled },
                        set: { launchAtLogin.set($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .tint(Palette.blue)
                }
            }

            WSGroup("Text Size") {
                WSGroupRow("Size", detail: "\(Int((fontScale.fontSize * 100).rounded()))%", first: true) {
                    HStack(spacing: 8) {
                        Text("A").styledFont(TypeRole.small).foregroundStyle(Palette.text2)
                        Slider(value: $fontScale.fontSize, in: FontScaleStore.range)
                            .frame(width: 150)
                            .accessibilityLabel("Text Size")
                        Text("A").styledFont(TypeRole.title, weight: .regular).foregroundStyle(Palette.text2)
                    }
                }
            }

            WSGroup("Updates") {
                WSGroupRow("Notify Me About New Versions", first: true) {
                    Toggle("Notify Me About New Versions", isOn: $notifyOnUpdates)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .tint(Palette.blue)
                }
                WSGroupRow("Version") {
                    Text("WhatSD \(AppIdentity.version)").styledFont(TypeRole.detail).foregroundStyle(Palette.text2)
                }
            }

            // Pro sections (the licence), last. None in a public build.
            ForEach(Array(ProRegistry.shared.settingsSections.enumerated()), id: \.offset) { _, section in
                section()
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 2)
        .padding(.bottom, 8)
        // The login item can be changed in System Settings while WhatSD runs,
        // so re-read it each time Settings appears.
        .onAppear { launchAtLogin.refresh() }
    }

    /// Shown under the launch-at-login toggle only when there's something to
    /// say: macOS is holding it off, or the last change failed.
    private var launchAtLoginNote: String? {
        if launchAtLogin.requiresApproval {
            return "Turned off in System Settings. Allow WhatSD under General > Login Items to switch it back on."
        }
        if let error = launchAtLogin.lastError {
            return "Couldn\u{2019}t change this: \(error)"
        }
        return nil
    }

    // MARK: - Footer

    // The WhatX family footer: menu-style rows in one card, like the other
    // areas (it replaces the rule that used to sit above it). Quitting still
    // goes through NSApplication.terminate, so a running test is confirmed
    // first.
    private var footer: some View {
        VStack(spacing: 0) {
            Button { NSApplication.shared.terminate(nil) } label: {
                HStack(spacing: 10) {
                    WSRowIcon("power")
                    Text("Quit WhatSD").styledFont(TypeRole.body)
                    Spacer(minLength: 8)
                    Text("v\(AppIdentity.version)").styledFont(TypeRole.detail, tabular: true)
                        .foregroundStyle(Palette.text2)
                }
            }
            .buttonStyle(.wsRow)
        }
        .wsCard(padding: 4)
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
    }
}

/// Offers its child exactly `cap` of height, whatever the parent offers, and
/// takes the child's answer as its size. ViewThatFits then chooses between the
/// content and its scrolling copy against the cap alone. A `.frame(maxHeight:)`
/// here instead grew to fill whatever height the popover window offered, which
/// centred the cards and pushed the header and footer out of view (v0.1.0).
struct CappedProposal: Layout {
    var cap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: cap)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: cap))
    }
}

/// One SD card: header with tile and verdict pill, its volumes, the key
/// values as nodes, the details, guidance, catalogue line and Pro controls.
struct CardView: View {
    let card: SDCard
    private let assessment: CounterfeitAssessment
    private let guidance: [GuidanceLine]

    init(card: SDCard) {
        self.card = card
        self.assessment = assessCounterfeit(card)   // compute once per card
        self.guidance = usageGuidance(for: card)
    }

    /// The top of the card, in order: header, volumes, tiles. Each section
    /// after the header sits below the card's shared rule (wsSection), the
    /// same one above GOOD FOR and CATALOGUE. A card with no mounted volume
    /// has no volumes section, so header and tiles have one rule between
    /// them. This departs from the canvas artboard, which had volumes at the
    /// bottom.
    enum TopSection: Hashable {
        case header, volumes, tiles

        var ruleAbove: Bool { self != .header }
    }

    /// Whether the detail rows sit below the shared rule.
    static let detailRowsRuleAbove = true

    static func topSections(for card: SDCard) -> [TopSection] {
        card.volumes.isEmpty ? [.header, .tiles] : [.header, .volumes, .tiles]
    }

    @ViewBuilder
    private func topSection(_ section: TopSection) -> some View {
        switch section {
        case .header:
            header
        case .volumes:
            // 12 pt between volumes, so each storage bar reads with its own row.
            VStack(alignment: .leading, spacing: 12) {
                ForEach(card.volumes) { volume in
                    VolumeRow(volume: volume)
                }
            }
        case .tiles:
            WSNodeRow([
                WSNode("Capacity", value: card.capacityInBytes.map(formatCapacity), sub: card.cardType),
                WSNode("Speed class", value: card.printedSpeedClass, sub: "Printed Class"),
                WSNode("Made", value: card.manufactureDate, sub: card.specVersion.map { "SD \($0)" }),
            ])
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            WSTile(systemImage: "sdcard.fill", tone: VerdictBadge.tone(for: assessment.verdict))
            VStack(alignment: .leading, spacing: 1) {
                Text(connectionLabel).styledFont(TypeRole.detail).foregroundStyle(Palette.text2)
                Text(card.productName ?? "Unknown Card")
                    .styledFont(TypeRole.title)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VerdictBadge(verdict: assessment.verdict)
        }
    }

    // Spacing follows the canvas: each section, the detail rows included,
    // sits below a rule (wsSection, 12 pt above and below the line).
    private var cardPanel: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.topSections(for: card), id: \.self) { section in
                if section.ruleAbove {
                    topSection(section).wsSection()
                } else {
                    topSection(section)
                }
            }

            let details = detailRows
            if !details.isEmpty {
                let rows = VStack(spacing: 0) {
                    ForEach(Array(details.enumerated()), id: \.offset) { index, row in
                        WSDetailRow(row.label, row.value, monospaced: row.monospaced, first: index == 0)
                    }
                }
                if Self.detailRowsRuleAbove {
                    rows.wsSection()
                } else {
                    rows.padding(.top, 8)
                }
            }

            if let bus = BusSectionRows.make(for: card) {
                BusSection(rows: bus).wsSection()
            }

            if card.connection == .builtIn {
                PrintedSection(card: card)
            }

            if !assessment.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(assessment.reasons, id: \.self) { reason in
                        WSInfoLine(reason, systemImage: "exclamationmark.triangle.fill", tone: .caution,
                                   textTone: .caution)
                    }
                }
                .wsTinted(.caution, padding: 10)
                .padding(.top, 12)
            }

            if !guidance.isEmpty {
                GuidanceSection(lines: guidance).wsSection(gap: 10)
            }

            CatalogueLineView(card: card).wsSection()
        }
        .wsCard()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardPanel
            // Pro contributions (Verify capacity, Speed test, ...) as rows in
            // one grouped card. Empty in a public build, where WhatSDPro is a
            // no-op stub that registers nothing.
            // Format Card (free) joins them for a card in the built-in slot,
            // and the destructive Pro rows (Full-card test) come last.
            let controls = ProRegistry.shared.cardControls.compactMap { $0(card) }
                + (FormatCardRouter.offers(card) ? [AnyView(FormatCardRow(card: card))] : [])
                + ProRegistry.shared.lastCardControls.compactMap { $0(card) }
            if !controls.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(controls.enumerated()), id: \.offset) { _, control in control }
                }
                .wsCard(padding: 4)
            }
        }
    }

    private var connectionLabel: String { Self.connectionLabel(card.connection) }

    static func connectionLabel(_ connection: ReaderConnection) -> String {
        switch connection {
        case .builtIn: return "Built-in Slot"
        // Volumes are still shown for a USB card; it's the card's CID registers
        // (manufacturer, serial, OEM ID) that the reader hides.
        case .usb: return "USB Reader (Card Registers Hidden)"
        case .unknown: return "Unknown Connection"
        }
    }

    /// Manufacturer, Link and Serial, leaving out any the card doesn't report.
    private var detailRows: [(label: String, value: String, monospaced: Bool)] {
        let rows: [(String, String?, Bool)] = [
            ("Manufacturer", card.manufacturerDisplay, false),
            ("Link", card.link?.summary, false),
            ("Serial", card.serialNumber, true),
        ]
        return rows.compactMap { label, value, mono in
            guard let value, !value.isEmpty else { return nil }
            return (label, value, mono)
        }
    }
}

/// The Bus section's rows: built-in slot only, hidden when nothing is known.
struct BusSection: View {
    let rows: BusSectionRows

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WSLabel("Bus").padding(.bottom, 2)
            ForEach(Array(rows.rows.enumerated()), id: \.offset) { index, row in
                WSDetailRow(row.label, row.value, first: index == 0)
            }
        }
    }
}

/// The Printed row: chips and where they came from (`PrintedRow`, free), with
/// Pro's Add/Edit control when registered. Redraws when saved grades change.
struct PrintedSection: View {
    let card: SDCard
    var catalogue: CardCatalogue = .shared
    @State private var revision = 0

    var body: some View {
        let pro = ProRegistry.shared.printedGrades?(card)
        let row = PrintedRow.make(saved: pro?.saved, catalogue: catalogue.model(for: card)?.grades,
                                  canEdit: pro != nil)
        Group {
            if let row {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 8) {
                        Text("Printed").styledFont(TypeRole.body).foregroundStyle(Palette.text2)
                        Spacer(minLength: 8)
                        if row.chips.isEmpty {
                            Text("Not set").styledFont(TypeRole.body, weight: .medium).foregroundStyle(Palette.text2)
                        } else {
                            HStack(spacing: 4) {
                                ForEach(row.chips, id: \.rawValue) { WSGradeChip($0.rawValue) }
                            }
                            .accessibilityElement(children: .combine)
                        }
                        if let edit = pro?.edit { edit }
                    }
                    if let note = row.note {
                        Text(note).styledFont(TypeRole.small).foregroundStyle(Palette.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 2)
                .wsSection()
            }
        }
        .id(revision)
        .onReceive(NotificationCenter.default.publisher(for: ProRegistry.printedGradesDidChange)) { _ in
            revision += 1
        }
    }
}

/// The "Good for" lines: plain-English use guidance from `usageGuidance`.
struct GuidanceSection: View {
    let lines: [GuidanceLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            WSLabel("Good for").padding(.bottom, 1)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                WSInfoLine(line.text, systemImage: icon(for: line.tone), tone: tone(for: line.tone))
            }
        }
    }

    private func icon(for tone: GuidanceLine.Tone) -> String {
        switch tone {
        case .good: return "checkmark.circle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .info: return "info.circle"
        }
    }

    private func tone(for tone: GuidanceLine.Tone) -> Tone {
        switch tone {
        case .good: return .good
        case .caution: return .caution
        case .info: return .neutral
        }
    }
}

struct VolumeRow: View {
    let volume: SDCardVolume

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            row
            // Used against free only: a per-category breakdown would mean
            // reading every file on the card. No bar when free is unknown.
            if let fraction = volume.usedFraction, let size = volume.sizeInBytes,
               let free = volume.freeSpaceInBytes {
                WSMeter(fraction: fraction,
                        accessibilityText: "\(formatCapacity(max(size - free, 0))) used, \(formatCapacity(free)) free")
            }
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            Image(systemName: "externaldrive.fill")
                .font(.system(size: 13))
                .foregroundStyle(Palette.text2)
                .frame(width: 15)
            VStack(alignment: .leading, spacing: 1) {
                // One line each: a long name truncates rather than wrapping
                // into the tiles below.
                Text(volume.name ?? "Untitled").styledFont(TypeRole.body, weight: .medium)
                    .lineLimit(1).truncationMode(.middle)
                Text(subtitle).styledFont(TypeRole.detail, tabular: true).foregroundStyle(Palette.text2)
                    .lineLimit(1)
            }
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if let fs = volume.fileSystem { parts.append(fs) }
        if let free = volume.freeSpaceInBytes, let size = volume.sizeInBytes {
            parts.append("\(formatCapacity(free)) free of \(formatCapacity(size))")
        }
        return parts.joined(separator: " \u{00B7} ")
    }
}

/// The identity verdict as a status pill.
struct VerdictBadge: View {
    let verdict: CounterfeitVerdict

    var body: some View {
        WSPill(text, systemImage: icon, tone: Self.tone(for: verdict))
    }

    static func tone(for verdict: CounterfeitVerdict) -> Tone {
        switch verdict {
        case .genuine: return .good
        case .suspect: return .caution
        case .unknown: return .neutral
        }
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
        case .genuine: return "checkmark"
        case .suspect: return "exclamationmark"
        case .unknown: return "questionmark"
        }
    }
}
