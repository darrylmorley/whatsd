import SwiftUI

// Font resizing for WhatSD panels, ported from WhatPort (WhatPortAppKit) so the
// family behaves consistently. The user picks a multiplier in Settings; every
// view reads the multiplier from the environment so one slider live-resizes
// the whole panel. On screen = token size x scale (TypeScale.onScreen).

// MARK: - Store

@MainActor
public final class FontScaleStore: ObservableObject {
    public static let shared = FontScaleStore()

    /// Allowed multiplier range, exposed so the Settings slider can bind to it.
    public nonisolated static let range: ClosedRange<Double> = 0.8...1.5

    /// Default multiplier: token sizes exactly (WhatX family rule).
    public nonisolated static let defaultScale: Double = 1.0

    /// Where the scale is saved.
    public nonisolated static let key = "app.whatsd.textScale"
    /// Builds before the family type scale saved here, with a default of 1.1
    /// and text drawn at size x scale / 1.1. Read only; never rewritten.
    public nonisolated static let legacyKey = "app.whatsd.fontSize"
    nonisolated static let legacyDefault = 1.1

    @Published public var fontSize: Double {
        didSet {
            let clamped = min(max(fontSize, Self.range.lowerBound), Self.range.upperBound)
            if clamped != fontSize { fontSize = clamped; return }
            guard fontSize != oldValue else { return }
            UserDefaults.standard.set(fontSize, forKey: Self.key)
        }
    }

    /// The scale to start with. A saved value wins; an old-style value is
    /// divided by 1.1 so text keeps the size it had on screen; with neither,
    /// the default. Clamped to the slider's range.
    public nonisolated static func initialScale(defaults: UserDefaults) -> Double {
        let saved = defaults.double(forKey: key)       // 0 when missing
        let legacy = defaults.double(forKey: legacyKey)
        let raw = saved > 0 ? saved : (legacy > 0 ? legacy / legacyDefault : defaultScale)
        return min(max(raw, range.lowerBound), range.upperBound)
    }

    /// Saves an old-style value under the new key once, converted, so the
    /// size survives a later build that stops reading the old key. Writes
    /// nothing when there is no old value or a new one already exists.
    public nonisolated static func migrateLegacyScale(defaults: UserDefaults) {
        guard defaults.object(forKey: key) == nil, defaults.double(forKey: legacyKey) > 0 else { return }
        defaults.set(initialScale(defaults: defaults), forKey: key)
    }

    private init() {
        Self.migrateLegacyScale(defaults: .standard)
        fontSize = Self.initialScale(defaults: .standard)
    }
}

// MARK: - Environment

private struct FontScaleKey: EnvironmentKey {
    static let defaultValue: Double = FontScaleStore.defaultScale
}

extension EnvironmentValues {
    public var fontScale: Double {
        get { self[FontScaleKey.self] }
        set { self[FontScaleKey.self] = newValue }
    }
}
