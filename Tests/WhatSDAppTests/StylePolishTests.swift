import XCTest
import SwiftUI
import AppKit
@testable import WhatSDAppKit
@testable import WhatSDApp

/// The family polish rules that live in the shared style as plain values.
final class StylePolishTests: XCTestCase {
    func testPopoverSurfaceIsGlassOnlyFromMacOS26() {
        XCTAssertEqual(PopoverSurface.kind(osMajor: 26), .glass)
        XCTAssertEqual(PopoverSurface.kind(osMajor: 27), .glass)
        XCTAssertEqual(PopoverSurface.kind(osMajor: 25), .material)
        XCTAssertEqual(PopoverSurface.kind(osMajor: 13), .material)
    }

    func testMissingNodeValueIsIdleAndReadsUnknown() {
        let missing = WSNode("Capacity", value: nil)
        XCTAssertTrue(missing.isIdle)
        XCTAssertEqual(missing.displayValue, "Unknown")

        let blank = WSNode("Speed class", value: "")
        XCTAssertTrue(blank.isIdle)
        XCTAssertEqual(blank.displayValue, "Unknown")

        let known = WSNode("Capacity", value: "15.93 GB")
        XCTAssertFalse(known.isIdle)
        XCTAssertEqual(known.displayValue, "15.93 GB")
    }

    func testPopoverIsTheFamilyWidth() {
        XCTAssertEqual(ContentView.width, 360)
    }

    func testTitlesAndValuesAreTrackedTighter() {
        XCTAssertEqual(TypeRole.title.tracking, -0.01)
        XCTAssertEqual(TypeRole.value.tracking, -0.01)
        XCTAssertEqual(TypeRole.value.weight, .semibold)
        // Stat tile values: the WhatX family size, shared with WhatBattery.
        XCTAssertEqual(TypeRole.value.size, 14)
        XCTAssertEqual(TypeRole.detail.tracking, 0)
    }
}

final class MotionTests: XCTestCase {
    func testPressedRowsScaleUnlessReduceMotion() {
        XCTAssertEqual(WSMotion.pressedScale(true, reduceMotion: false), 0.98)
        XCTAssertEqual(WSMotion.pressedScale(false, reduceMotion: false), 1)
        XCTAssertEqual(WSMotion.pressedScale(true, reduceMotion: true), 1)
    }

    func testHoverFadeIsOffUnderReduceMotion() {
        XCTAssertNotNil(WSMotion.hover(false))
        XCTAssertNil(WSMotion.hover(true))
    }
}

final class PopoverGlassTests: XCTestCase {
    /// The canvas's glass tint: rgba(246,246,249,.74) light; dark is
    /// #1c1c20 at .85, offsetting the dark popover's lift (see Palette).
    func testPopoverGlassMatchesTheCanvas() {
        func resolved(_ name: NSAppearance.Name) -> [Int] {
            var out: [Int] = []
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                let c = NSColor(Palette.popoverGlass).usingColorSpace(.sRGB)!
                out = [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent].map { Int(($0 * 255).rounded()) }
            }
            return out
        }
        XCTAssertEqual(resolved(.aqua), [246, 246, 249, 189])
        XCTAssertEqual(resolved(.darkAqua), [28, 28, 32, 217])
    }
}

@MainActor
final class PopoverSizingTests: XCTestCase {
    /// On SDK 26+ a popover that resizes after showing keeps its bottom edge,
    /// so it must take its size from the content before it shows: no
    /// placeholder contentSize, and the host reports its preferred size.
    func testPopoverSizesFromItsContent() throws {
        let popover = AppDelegate.makePopover(rootView: Text("x"))
        let hosting = try XCTUnwrap(popover.contentViewController as? NSHostingController<Text>)
        XCTAssertEqual(hosting.sizingOptions, [.preferredContentSize])
    }
}

/// A disabled filled button is grey, not a washed-out version of its colour,
/// so a disabled red Erase Card doesn't look broken.
final class ButtonColourTests: XCTestCase {
    func testDisabledFilledButtonsAreGrey() {
        for kind in [WSButtonStyle.Kind.primary, .destructive] {
            let disabled = WSButtonStyle.colors(kind, enabled: false)
            XCTAssertEqual(disabled.background, Palette.fill)
            XCTAssertEqual(disabled.foreground, Palette.text2)
        }
        XCTAssertEqual(WSButtonStyle.colors(.destructive, enabled: true).background, Palette.red)
        XCTAssertEqual(WSButtonStyle.colors(.primary, enabled: true).background, Palette.blue)
    }
}

/// Footer row icons: 13 pt at Text Size 1.0 (the family size set in
/// WhatGPU), scaled with the Text Size, in an unchanged 16 pt slot.
final class RowIconTests: XCTestCase {
    func testFooterIconSize() {
        XCTAssertEqual(WSRowIcon.size, 13)
        XCTAssertEqual(WSRowIcon.slot, 16)
        XCTAssertEqual(WSRowIcon.pointSize(scale: 1.0), 13)
        XCTAssertEqual(WSRowIcon.pointSize(scale: 1.5), 19.5, accuracy: 1e-9)
    }
}
