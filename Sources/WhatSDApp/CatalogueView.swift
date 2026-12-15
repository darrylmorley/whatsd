import SwiftUI
import AppKit
import WhatSDCore
import WhatSDAppKit

/// The card panel's catalogue line and "Report this card" button. Free.
/// Wording comes from `CardCatalogue.line(for:)` (Core, tested).
struct CatalogueLineView: View {
    let card: SDCard
    @State private var shortenedNotice = false

    private var line: CatalogueLine { CardCatalogue.shared.line(for: card) }

    var body: some View {
        let line = self.line
        VStack(alignment: .leading, spacing: 6) {
            WSLabel("Catalogue")
            HStack(alignment: .center, spacing: 10) {
                Button {
                    CatalogueRouter.shared.open(selecting: line.model)
                } label: {
                    // Text only, as on the canvas; a warning keeps its triangle,
                    // which carries the fake-report state.
                    if line.tone == .warning {
                        WSInfoLine(line.text, systemImage: "exclamationmark.triangle.fill",
                                   tone: tone(line.tone), textTone: .caution)
                    } else {
                        Text(line.text)
                            .styledFont(TypeRole.detail)
                            .foregroundStyle(Palette.text2)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)
                .help("Open the Card Catalogue")

                if line.canReport {
                    Button("Report This Card\u{2026}") { report() }
                        .buttonStyle(.ws)
                        .fixedSize()
                        .help("Opens a pre-filled GitHub issue for you to review and submit. Needs a GitHub account. Your card\u{2019}s serial number is never included.")
                }
            }
            if line.canReport {
                if shortenedNotice {
                    Text("The report was shortened to fit. Add anything missing on GitHub.")
                        .styledFont(TypeRole.detail)
                        .foregroundStyle(Palette.text2)
                }
            }
        }
    }

    private func tone(_ tone: CatalogueLine.Tone) -> Tone {
        switch tone {
        case .neutral: return .neutral
        case .info: return .info
        case .warning: return .caution
        }
    }

    private func report() {
        let results = ProRegistry.shared.reportResults?(card)
        guard let fields = CardReportFields(
            card: card, appVersion: AppIdentity.version,
            speed: results?.speed, capacityTest: results?.capacity ?? .none,
            // Only the user's saved grades; catalogue grades never go in a report.
            savedGrades: ProRegistry.shared.printedGrades?(card)?.saved) else { return }
        let (url, shortened) = CardReportLink.url(for: fields)
        shortenedNotice = shortened
        NSWorkspace.shared.open(url)
    }
}

/// The Card Catalogue window: search, list and detail. Free.
struct CatalogueView: View {
    let catalogue: CardCatalogue
    @State private var query = ""
    @State private var selection: CardModelFingerprint?
    @FocusState private var listFocused: Bool

    init(catalogue: CardCatalogue, initialSelection: CardModelFingerprint?) {
        self.catalogue = catalogue
        _selection = State(initialValue: initialSelection)
    }

    private var results: [CatalogueModel] { catalogue.search(query) }

    /// The selection after an arrow key: up and down move one row and stop
    /// at the ends; nothing selected starts at the first row.
    static func moved<ID: Equatable>(_ current: ID?, in ids: [ID], direction: MoveCommandDirection) -> ID? {
        guard !ids.isEmpty else { return nil }
        guard let current, let index = ids.firstIndex(of: current) else { return ids[0] }
        switch direction {
        case .up: return ids[max(index - 1, 0)]
        case .down: return ids[min(index + 1, ids.count - 1)]
        default: return current
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    TextField("Search brand, model or manufacturer", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .padding(10)
                    WSSeparator()
                    list
                }
                .frame(width: 260)
                WSSeparator(vertical: true)
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            WSSeparator()
            Text(footer)
                .styledFont(TypeRole.small)
                .foregroundStyle(Palette.text2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
        }
        .frame(minWidth: 560, minHeight: 360)
        .foregroundStyle(Palette.text)
        .wsWindowBackground()
        // Don't leave a model selected that the search has hidden.
        .onChange(of: query) { _ in
            if let selected = selection, !results.contains(where: { $0.fingerprint == selected }) {
                selection = nil
            }
        }
    }

    private var footer: String {
        let updated = catalogue.updated.isEmpty ? "" : " Updated \(catalogue.updated)."
        return "Built from reports reviewed by the WhatSD developer.\(updated) Report a card from its panel to add it."
    }

    @ViewBuilder
    private var list: some View {
        if catalogue.models.isEmpty {
            placeholder("The catalogue is empty so far. Report your cards from their panel to add them.")
        } else if results.isEmpty {
            placeholder("No models match.")
        } else {
            // The guide's sidebar rows: selection is a pale blue highlight.
            // Not a List, so the arrow keys are handled here (onMoveCommand).
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(results) { model in
                            Button {
                                selection = model.fingerprint
                                listFocused = true
                            } label: {
                                CatalogueRow(model: model)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(selection == model.fingerprint ? Palette.blueTint : .clear,
                                                in: RoundedRectangle(cornerRadius: 8))
                                    .contentShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selection == model.fingerprint ? .isSelected : [])
                            .id(model.fingerprint)
                        }
                    }
                    .padding(8)
                }
                .focusable()
                .focused($listFocused)
                .onMoveCommand { direction in
                    selection = Self.moved(selection, in: results.map(\.fingerprint), direction: direction)
                    if let selection { proxy.scrollTo(selection) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Card models")
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let fingerprint = selection, let model = catalogue.models.first(where: { $0.fingerprint == fingerprint }) {
            CatalogueDetail(model: model)
        } else {
            placeholder(catalogue.models.isEmpty ? "" : "Select a model.")
        }
    }

    private func placeholder(_ text: String) -> some View {
        Text(text)
            .styledFont(TypeRole.body)
            .foregroundStyle(Palette.text2)
            .multilineTextAlignment(.center)
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private func modelTitle(_ model: CatalogueModel) -> String {
    [model.brand, model.model].compactMap { $0 }.joined(separator: " ").nonEmpty ?? model.fingerprint.pnm
}

private extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

private struct CatalogueRow: View {
    let model: CatalogueModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(modelTitle(model)).styledFont(TypeRole.heading)
                Spacer()
                CatalogueVerdictBadge(verdict: model.verdict)
            }
            Text(summary).styledFont(TypeRole.small).foregroundStyle(Palette.text2)
        }
        .padding(.vertical, 2)
    }

    private var summary: String {
        let reports = model.reportCount == 1 ? "1 report" : "\(model.reportCount) reports"
        if let typical = model.write.typical {
            return String(format: "Write %.0f MB/s \u{00B7} %@", typical, reports)
        }
        return reports
    }
}

private struct CatalogueVerdictBadge: View {
    let verdict: CatalogueModel.Verdict

    var body: some View {
        if let (text, tone) = style {
            WSPill(text, tone: tone)
        }
    }

    private var style: (String, Tone)? {
        switch verdict {
        case .unrated: return nil
        case .genuine: return ("Genuine", .good)
        case .suspect: return ("Suspect", .caution)
        case .confirmedFake: return ("Fake", .danger)
        case .mixed: return ("Fakes Reported", .caution)
        }
    }
}

struct CatalogueDetail: View {
    /// A value, not a label: lower case after the number.
    static func fakeCapacityValue(_ fake: Int, of total: Int) -> String {
        "\(fake) of \(total) \(total == 1 ? "report" : "reports")"
    }

    let model: CatalogueModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(modelTitle(model)).styledFont(TypeRole.title)
                    CatalogueVerdictBadge(verdict: model.verdict)
                }
                if model.verdict == .mixed {
                    Text("Both genuine and fake cards have been reported with this identity. Fakes often copy a real card\u{2019}s identity, so a match doesn\u{2019}t prove a card is genuine.")
                        .styledFont(TypeRole.small)
                        .foregroundStyle(Palette.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 6) {
                    row("Manufacturer", model.manufacturer ?? String(format: "0x%02X (unrecognised)", model.fingerprint.mid))
                    row("Product Name", model.fingerprint.pnm)
                    row("OEM ID", model.fingerprint.oid)
                    row("Revision", model.fingerprint.prv)
                    row("Sizes Seen", model.advertisedSizes.map(formatCapacity).joined(separator: ", "))
                    row("Printed Class", model.printedClasses.joined(separator: ", "))
                    row("Reports", "\(model.reportCount)")
                    row("Write", speed(model.write))
                    row("Read", speed(model.read))
                    if model.fakeReports > 0 {
                        row("Fake Capacity", Self.fakeCapacityValue(model.fakeReports, of: model.reportCount))
                    }
                }
                if !model.issues.isEmpty {
                    HStack(spacing: 8) {
                        Text("Reports:").styledFont(TypeRole.small).foregroundStyle(Palette.text2)
                        ForEach(model.issues, id: \.self) { issue in
                            Link("#\(issue)", destination: AppIdentity.githubURL.appendingPathComponent("issues/\(issue)"))
                                .styledFont(TypeRole.small)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func speed(_ figure: SpeedFigure) -> String {
        switch figure.count {
        case 0: return "No results yet"
        case 1: return String(format: "%.0f MB/s (1 report)", figure.values[0])
        case 2: return String(format: "%.0f and %.0f MB/s", figure.values[0], figure.values[1])
        default:
            return String(format: "typical %.0f MB/s, %.0f to %.0f (%d reports)",
                          figure.typical ?? 0, figure.values.first ?? 0, figure.values.last ?? 0, figure.count)
        }
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String) -> some View {
        if !value.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(label).styledFont(TypeRole.body).foregroundStyle(Palette.text2).wsLabelColumn(110)
                Text(value).styledFont(TypeRole.body).textSelection(.enabled)
            }
        }
    }
}
