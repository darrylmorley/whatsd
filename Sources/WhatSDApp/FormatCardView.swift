import SwiftUI
import WhatSDCore
import WhatSDAppKit

/// The Format Card window (free): what will be lost, the format and name,
/// a typed confirmation, then progress and the result. Every safety check is
/// in `FormatSafety` and `CardFormatter`; this view only shows them.
struct FormatCardView: View {
    @ObservedObject var model: FormatCardModel
    var close: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content.padding(16)
            WSSeparator()
            footer
        }
        .frame(width: 420)
        .buttonStyle(.ws)
        .wsWindowBackground()
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            cardHeader
            switch model.phase {
            case .ready: readyView
            case .refused(let reasons): refusedView(reasons)
            case .formatting: formattingView
            case .formatted(let volumeName): formattedView(volumeName)
            case .failed(let message):
                resultLine("Format Failed", detail: message, systemImage: "xmark.octagon.fill", tone: .danger)
            case .removed:
                resultLine("Card Removed",
                           detail: "The card was removed before or while formatting. Put it back and format it again; its contents may be unreadable.",
                           systemImage: "exclamationmark.triangle.fill", tone: .caution)
            }
        }
    }

    /// The card, the way the popover shows it: tile, name, slot and size.
    private var cardHeader: some View {
        HStack(spacing: 12) {
            WSTile(systemImage: "sdcard.fill", tone: .neutral)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.card.productName ?? "SD Card").styledFont(TypeRole.title).lineLimit(1)
                Text("Built-in Slot \u{00B7} \(formatCapacity(model.capacity))")
                    .styledFont(TypeRole.detail, tabular: true)
                    .foregroundStyle(Palette.text2)
            }
        }
    }

    private var readyView: some View {
        VStack(alignment: .leading, spacing: 16) {
            erasedSection
            formatSection
            nameSection
        }
    }

    /// Everything that will be lost: each volume with its storage bar.
    private var erasedSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label {
                Text("Everything on This Card Will Be Erased").styledFont(TypeRole.heading)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tone.danger.color)
            }
            .padding(.horizontal, 4)
            WSGroup {
                if model.card.volumes.isEmpty {
                    WSGroupRow("No Volume Mounted", detail: "The whole card is still erased.", first: true) { EmptyView() }
                }
                ForEach(model.card.volumes) { volume in
                    volumeRow(volume, first: volume.id == model.card.volumes.first?.id)
                }
            }
            if model.weakIdentity {
                Text("This card reports a blank serial number, common on unbranded cards. WhatSD still checks it\u{2019}s the same card, not taken out or swapped, right before erasing.")
                    .styledFont(TypeRole.small)
                    .foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }

    private func volumeRow(_ volume: SDCardVolume, first: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if !first { WSSeparator() }
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(volume.name ?? "Untitled").styledFont(TypeRole.body, weight: .medium).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(usedLine(volume)).styledFont(TypeRole.detail, tabular: true).foregroundStyle(Palette.text2)
                }
                if let fraction = volume.usedFraction, let size = volume.sizeInBytes, let free = volume.freeSpaceInBytes {
                    WSMeter(fraction: fraction,
                            accessibilityText: "\(formatCapacity(max(size - free, 0))) used, \(formatCapacity(free)) free")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }

    private func usedLine(_ volume: SDCardVolume) -> String {
        guard let size = volume.sizeInBytes, let free = volume.freeSpaceInBytes else { return "Size Unknown" }
        return "\(formatCapacity(max(size - free, 0))) used of \(formatCapacity(size))"
    }

    /// The format as selectable rows, the standard's choice first.
    private var formatSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            WSGroup("Format") {
                ForEach(Array(model.choices.enumerated()), id: \.element) { index, system in
                    FormatChoiceRow(title: system == model.recommended ? "\(system.displayName) (Recommended)"
                                                                         : system.displayName,
                                    detail: Self.description(of: system),
                                    selected: model.fileSystem == system,
                                    first: index == 0) { model.fileSystem = system }
                }
            }
            if let warning = model.warning {
                WSInfoLine(warning, systemImage: "exclamationmark.triangle.fill", tone: .caution, textTone: .caution)
                    .padding(.horizontal, 4)
            }
        }
    }

    static func description(of system: FormatFileSystem) -> String {
        switch system {
        case .fat32: return "Works in cameras and computers. Files under 4 GB."
        case .exfat: return "No 4 GB file limit. Some older devices can\u{2019}t read it."
        case .fat16: return "For cards of 2 GB or less. Works in older devices."
        }
    }

    /// The new name and the typed confirmation, as a settings-style group.
    private var nameSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            WSGroup("Name and Confirm") {
                WSGroupRow("Name", detail: nameDetail, first: true) {
                    TextField(VolumeNameRules.defaultName(for: model.fileSystem), text: $model.name)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                }
                WSGroupRow("Type \u{201C}\(model.confirmationWord)\u{201D}", detail: "To confirm the erase.") {
                    TextField(model.confirmationWord, text: $model.typed)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 150)
                        .accessibilityLabel("Type \(model.confirmationWord) to confirm")
                }
            }
            if case .failure(let error) = model.nameResult {
                WSInfoLine(error.message, systemImage: "xmark.circle.fill", tone: .danger, textTone: .danger)
                    .padding(.horizontal, 4)
            }
        }
    }

    private var nameDetail: String {
        model.fileSystem == .exfat ? "Up to 11 characters." : "Up to 11 characters, saved in capitals."
    }

    private func refusedView(_ reasons: [FormatRefusal]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This Card Can\u{2019}t Be Formatted").styledFont(TypeRole.heading)
            ForEach(reasons, id: \.self) { reason in
                WSInfoLine(reason.message, systemImage: "exclamationmark.triangle.fill", tone: .caution,
                           textTone: .caution)
            }
        }
    }

    private var formattingView: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            VStack(alignment: .leading, spacing: 2) {
                Text("Erasing\u{2026}").styledFont(TypeRole.heading)
                Text("Don\u{2019}t remove the card.").styledFont(TypeRole.detail).foregroundStyle(Palette.text2)
            }
        }
    }

    private func formattedView(_ volumeName: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            resultLine("Card Formatted",
                       detail: "The card is now \(model.fileSystem.displayName), named \(volumeName).",
                       systemImage: "checkmark.circle.fill", tone: .good)
            WSInfoLine("For a camera, format it once more in the camera.", systemImage: "camera", tone: .neutral)
        }
    }

    private func resultLine(_ title: String, detail: String, systemImage: String, tone: Tone) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: systemImage).foregroundStyle(tone.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).styledFont(TypeRole.heading)
                Text(detail).styledFont(TypeRole.body).foregroundStyle(Palette.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            Spacer()
            switch model.phase {
            case .ready:
                Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
                Button("Erase Card") { model.erase() }
                    .buttonStyle(.ws(.destructive))
                    .disabled(!model.canErase)
            case .formatting:
                EmptyView()
            default:
                Button("Done") { close() }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.ws(.primary))
            }
        }
        .styledFont(TypeRole.body)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}

/// One choice in a settings-style group: title, description, and a check
/// mark when selected. The whole row is the button.
private struct FormatChoiceRow: View {
    let title: String
    let detail: String
    let selected: Bool
    let first: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !first { WSSeparator() }
            Button(action: action) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).styledFont(TypeRole.body, weight: selected ? .medium : .regular)
                            .foregroundStyle(Palette.text)
                        Text(detail).styledFont(TypeRole.detail).foregroundStyle(Palette.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 16))
                        .foregroundStyle(selected ? Palette.blue : Palette.text2)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

/// The free "Format Card…" row on a card in the built-in slot.
struct FormatCardRow: View {
    let card: SDCard

    var body: some View {
        Button { FormatCardRouter.shared.open(card) } label: {
            HStack(spacing: 10) {
                Image(systemName: "eraser")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Palette.text2)
                    .frame(width: 16, height: 16)
                Text("Format Card\u{2026}").styledFont(TypeRole.body)
                Spacer(minLength: 6)
            }
        }
        .buttonStyle(.wsRow)
    }
}
