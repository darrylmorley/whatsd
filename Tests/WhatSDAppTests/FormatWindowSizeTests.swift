import XCTest
import SwiftUI
import AppKit
@testable import WhatSDApp
@testable import WhatSDCore
import WhatSDAppKit

/// The Format Card window, built the way AppDelegate builds it, must be at
/// least as tall as its content, or rows overlap (seen in the live app).
@MainActor
final class FormatWindowSizeTests: XCTestCase {
    func testWindowIsTallEnoughForItsContent() throws {
        var card = SDCard(productName: "SMI", serialNumber: "0x00000000", capacityInBytes: 31_666_995_200,
                          bsdName: "disk99", connection: .builtIn,
                          volumes: [SDCardVolume(name: "SDCARD", sizeInBytes: 31_650_480_128,
                                                 freeSpaceInBytes: 31_648_497_664)])
        card.writeProtectEnabled = false
        let candidate = FormatCandidate(bsdName: "disk99", isWholeDisk: true, isBuiltInSDSlotMedia: true,
                                        holdsBootVolume: false, hasSystemContent: false, sizeInBytes: 31_666_995_200,
                                        serialNumber: "0x00000000", volumeIDs: ["SDCARD"], volumeNames: ["SDCARD"],
                                        writeProtected: false, mediaID: 7)
        let model = FormatCardModel.preview(card: card, candidate: candidate, phase: .ready)
        let window = Self.window(for: model)
        let content = try XCTUnwrap(window.contentView)
        content.layoutSubtreeIfNeeded()
        let needed = content.fittingSize.height
        XCTAssertGreaterThanOrEqual(window.contentLayoutRect.height + 0.5, needed,
                                    "window \(window.contentLayoutRect.height) pt, content needs \(needed) pt")
    }

    static func window(for model: FormatCardModel) -> NSWindow {
        AppDelegate.makeFormatWindow(FormatCardView(model: model)
            .environment(\.fontScale, FontScaleStore.defaultScale), changes: model.objectWillChange)
    }

    static func card() -> (SDCard, FormatCandidate) {
        var card = SDCard(productName: "SD16G", serialNumber: "0x12345678", capacityInBytes: 15_523_119_104,
                          bsdName: "disk98", connection: .builtIn,
                          volumes: [SDCardVolume(name: "NIKON D3200", sizeInBytes: 15_481_208_832,
                                                 freeSpaceInBytes: 12_686_557_184)])
        card.writeProtectEnabled = false
        let candidate = FormatCandidate(bsdName: "disk98", isWholeDisk: true, isBuiltInSDSlotMedia: true,
                                        holdsBootVolume: false, hasSystemContent: false,
                                        sizeInBytes: 15_523_119_104, serialNumber: "0x12345678",
                                        volumeIDs: ["NIKON D3200"], volumeNames: ["NIKON D3200"],
                                        writeProtected: false, mediaID: 8)
        return (card, candidate)
    }

    /// Live crash, 7 Dec: with the window following the content's preferred
    /// size (a constraint at priority 501), the content's half-point height
    /// never matched the whole-point window, so each layout pass resized the
    /// window until AppKit aborted. The window must size from its content
    /// once, to a whole point, with no content-size constraint left in place.
    func testWindowHasNoContentSizeConstraintAndWholePointHeight() throws {
        let (card, candidate) = Self.card()
        let phases: [FormatCardModel.Phase] = [
            .ready, .refused([.cardChanged, .notBuiltInSlot]), .removed, .formatting,
            .formatted(volumeName: "SDCARD"), .failed("diskutil failed with a long message that wraps."),
        ]
        for phase in phases {
            let window = Self.window(for: FormatCardModel.preview(card: card, candidate: candidate, phase: phase))
            let content = try XCTUnwrap(window.contentView)
            content.layoutSubtreeIfNeeded()
            let constraints = (content.superview?.constraints ?? []) + content.constraints
            XCTAssertFalse(constraints.contains { "\($0)".contains("preferredContentSize") },
                           "\(phase): window follows the content's preferred size")
            let height = window.contentLayoutRect.height
            XCTAssertEqual(height, height.rounded(), "\(phase): content height \(height) is not a whole point")
            XCTAssertGreaterThanOrEqual(height + 0.5, content.fittingSize.height, "\(phase)")
        }
    }

    /// The window still grows when the content does: a name error line
    /// appears under the name field.
    func testWindowGrowsWhenContentGrows() throws {
        let (card, candidate) = Self.card()
        let model = FormatCardModel.preview(card: card, candidate: candidate, phase: .ready)
        let window = Self.window(for: model)
        let before = window.contentLayoutRect.height
        model.name = "A NAME THAT IS FAR TOO LONG"
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let after = window.contentLayoutRect.height
        XCTAssertGreaterThan(after, before + 5, "window \(before) -> \(after) pt")
        XCTAssertEqual(after, after.rounded())
    }
}
