import Foundation
import Combine
import WhatSDCore
import WhatSDDarwinBackend
import WhatSDAppKit

/// Asks the app to open the Format Card window for a card. Free; separate
/// from the Pro window so a running test's window is never replaced.
@MainActor
final class FormatCardRouter {
    static let shared = FormatCardRouter()
    private init() {}
    let openRequests = PassthroughSubject<SDCard, Never>()
    func open(_ card: SDCard) { openRequests.send(card) }

    /// The popover offers Format Card only for a card in the built-in slot
    /// with a known disk. The window still checks every rule.
    static func offers(_ card: SDCard) -> Bool {
        card.connection == .builtIn && !(card.bsdName ?? "").isEmpty
    }
}

/// The Format Card window's state. All safety decisions come from
/// `FormatSafety` (Core) and `CardFormatter` (backend); this only holds the
/// user's choices and the phase.
@MainActor
final class FormatCardModel: ObservableObject {
    enum Phase: Equatable {
        case ready
        case refused([FormatRefusal])
        case formatting
        case formatted(volumeName: String)
        case failed(String)
        case removed
    }

    let card: SDCard
    let candidate: FormatCandidate?
    private let target: ValidatedTarget?
    private let formatter: CardFormatter?
    private let onFormatted: (FormatFileSystem, String) -> Void

    @Published private(set) var phase: Phase
    @Published var fileSystem: FormatFileSystem
    @Published var name = ""
    @Published var typed = ""

    init(card: SDCard, clicked: SDCard? = nil, candidate: FormatCandidate?, testRunning: Bool, formatter: CardFormatter?,
         onFormatted: @escaping (FormatFileSystem, String) -> Void = { _, _ in }) {
        self.card = card
        self.candidate = candidate
        self.formatter = formatter
        self.onFormatted = onFormatted
        let size = candidate?.sizeInBytes ?? card.capacityInBytes ?? 0
        fileSystem = FormatFileSystem.recommended(forCapacity: size)
        let clickedDiffers = clicked.map { $0.serialNumber != card.serialNumber || $0.bsdName != card.bsdName } ?? false
        let diskDiffers = candidate.map { $0.serialNumber != card.serialNumber || $0.bsdName != card.bsdName } ?? false
        if clickedDiffers || diskDiffers {
            // The card in the slot is not the one the user clicked, or the
            // disk read (a separate read) found a different card.
            target = nil
            phase = .refused([.cardChanged])
        } else if let candidate {
            switch FormatSafety.validate(candidate, testRunning: testRunning) {
            case .success(let target): self.target = target; phase = .ready
            case .failure(let refusals): target = nil; phase = .refused(refusals.reasons)
            }
        } else {
            target = nil
            phase = .removed
        }
    }

    /// The real model: reads the card and disk now and erases with diskutil.
    /// The window shows the card in the slot now, not the popover's copy, and
    /// opens refused if that is a different card than the one clicked.
    static func live(clicked: SDCard,
                     onFormatted: @escaping (SDCard, FormatFileSystem, String) -> Void) -> FormatCardModel {
        let reader = FormatCandidateReader()
        let testRunning: @MainActor () -> Bool = { ProWindowRouter.shared.activeSession?.isRunning ?? false }
        let formatter = CardFormatter(readCandidate: { reader.candidate(bsdName: $0) },
                                      isTestRunning: testRunning, runner: DiskutilEraseRunner())
        let fresh = clicked.bsdName.flatMap { bsd in
            ((try? IOKitSDCardProvider().snapshot()) ?? []).first { $0.bsdName == bsd }
        }
        let card = fresh ?? clicked
        let candidate = fresh.flatMap { $0.bsdName.flatMap { reader.candidate(bsdName: $0) } }
        let model = FormatCardModel(card: card, clicked: clicked, candidate: candidate, testRunning: testRunning(),
                                    formatter: formatter)
        model.onFormattedCard = { [weak model] system, name in
            if let model { onFormatted(model.card, system, name) }
        }
        return model
    }

    /// Set by `live`: reports the formatted card itself (not the popover's copy).
    private var onFormattedCard: ((FormatFileSystem, String) -> Void)?

    /// The card's serial reads all zeros: the window notes it.
    var weakIdentity: Bool { candidate.map(FormatSafety.hasWeakIdentity) ?? false }

    var capacity: Int64 { candidate?.sizeInBytes ?? card.capacityInBytes ?? 0 }
    var choices: [FormatFileSystem] { FormatFileSystem.choices(forCapacity: capacity) }
    var recommended: FormatFileSystem { FormatFileSystem.recommended(forCapacity: capacity) }
    var warning: String? { FormatFileSystem.warning(for: fileSystem, capacity: capacity) }
    var nameResult: Result<String, VolumeNameError> { VolumeNameRules.normalized(name, for: fileSystem) }
    var confirmationWord: String { candidate.map(FormatSafety.confirmationWord) ?? "FORMAT" }

    var canErase: Bool {
        phase == .ready && target != nil && typed == confirmationWord && (try? nameResult.get()) != nil
    }

    func erase() {
        guard canErase, let target, let formatter else { return }
        switch FormatSafety.confirm(target, typed: typed, fileSystem: fileSystem, name: name) {
        case .failure(let refusal):
            phase = .refused([refusal])
        case .success(let confirmed):
            phase = .formatting
            ProWindowRouter.shared.isFormatting = true
            Task { @MainActor in
                let result = await formatter.format(confirmed)
                ProWindowRouter.shared.isFormatting = false
                switch result {
                case .formatted(let volumeName):
                    phase = .formatted(volumeName: volumeName)
                    onFormatted(confirmed.fileSystem, volumeName)
                    onFormattedCard?(confirmed.fileSystem, volumeName)
                case .refused(let reasons): phase = .refused(reasons)
                case .cardRemoved: phase = .removed
                case .failed(let message): phase = .failed(message)
                }
            }
        }
    }

    /// For renders and tests: a model in a given phase, no disk involved.
    static func preview(card: SDCard, candidate: FormatCandidate?, phase: Phase,
                        fileSystem: FormatFileSystem? = nil, name: String = "", typed: String = "") -> FormatCardModel {
        let model = FormatCardModel(card: card, candidate: candidate, testRunning: false, formatter: nil)
        model.phase = phase
        if let fileSystem { model.fileSystem = fileSystem }
        model.name = name
        model.typed = typed
        return model
    }
}
