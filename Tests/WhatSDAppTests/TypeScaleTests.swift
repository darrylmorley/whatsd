import XCTest
import SwiftUI
import WhatSDAppKit

/// The WhatX family type scale: ten tokens, one formula (token x scale).
final class TypeScaleTests: XCTestCase {
    func testTheTenTokens() {
        let tokens: [(TypeSpec, Double, Font.Weight)] = [
            (TypeRole.hero, 44, .bold),
            (TypeRole.largeTitle, 17, .semibold),
            (TypeRole.title, 15, .semibold),
            (TypeRole.value, 14, .semibold),
            (TypeRole.body, 13, .regular),
            (TypeRole.heading, 13, .semibold),
            (TypeRole.detail, 12, .regular),
            (TypeRole.small, 11, .regular),
            (TypeRole.caption, 10.5, .semibold),
            (TypeRole.badge, 9.5, .bold),
        ]
        for (index, (spec, size, weight)) in tokens.enumerated() {
            XCTAssertEqual(spec.size, size, "token \(index)")
            XCTAssertEqual(spec.weight, weight, "token \(index)")
        }
        XCTAssertGreaterThan(TypeRole.caption.tracking, 0, "uppercase captions are tracked")
    }

    func testDefaultScaleIsOne() {
        XCTAssertEqual(FontScaleStore.defaultScale, 1.0)
        XCTAssertEqual(TypeScale.onScreen(13, scale: FontScaleStore.defaultScale), 13)
        XCTAssertEqual(TypeScale.onScreen(13, scale: 1.2), 15.6, accuracy: 1e-9)
    }

    /// Old builds stored a scale whose default was 1.1 and drew sizes as
    /// size x scale / 1.1. A saved value converts to scale / 1.1 so text keeps
    /// its on-screen size; no saved value means the token sizes exactly.
    func testSavedScaleMigratesToTheSameOnScreenSize() throws {
        let suite = "whatsd-typescale-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(FontScaleStore.initialScale(defaults: defaults), 1.0)

        defaults.set(1.32, forKey: FontScaleStore.legacyKey)
        XCTAssertEqual(FontScaleStore.initialScale(defaults: defaults), 1.2, accuracy: 1e-9)

        defaults.set(0.8, forKey: FontScaleStore.legacyKey)   // 0.727 is below the range
        XCTAssertEqual(FontScaleStore.initialScale(defaults: defaults), FontScaleStore.range.lowerBound)

        defaults.set(1.4, forKey: FontScaleStore.key)          // a new-style value wins
        XCTAssertEqual(FontScaleStore.initialScale(defaults: defaults), 1.4)
        XCTAssertEqual(defaults.double(forKey: FontScaleStore.legacyKey), 0.8, "legacy value is never rewritten")
    }

    /// The converted value is saved once under the new key, so the size
    /// survives a later build that stops reading the old key.
    func testMigrationSavesTheConvertedValueOnce() throws {
        let suite = "whatsd-typescale-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        FontScaleStore.migrateLegacyScale(defaults: defaults)
        XCTAssertNil(defaults.object(forKey: FontScaleStore.key), "nothing saved, nothing written")

        defaults.set(1.32, forKey: FontScaleStore.legacyKey)
        FontScaleStore.migrateLegacyScale(defaults: defaults)
        XCTAssertEqual(defaults.double(forKey: FontScaleStore.key), 1.2, accuracy: 1e-9)

        defaults.set(1.4, forKey: FontScaleStore.key)
        FontScaleStore.migrateLegacyScale(defaults: defaults)
        XCTAssertEqual(defaults.double(forKey: FontScaleStore.key), 1.4, "an existing value is kept")
        XCTAssertEqual(defaults.double(forKey: FontScaleStore.legacyKey), 1.32, "legacy value is never rewritten")
    }
}
