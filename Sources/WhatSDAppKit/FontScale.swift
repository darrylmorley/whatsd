import SwiftUI

// Font resizing for WhatSD panels, ported from WhatPort (WhatPortAppKit) so the
// family behaves consistently. The user picks a multiplier in Settings; every
// view uses `.scaledFont(...)` instead of `.font(...)`, reading the multiplier
// from the environment so one slider live-resizes the whole panel.
//
// Base sizes mirror WhatPort's. WhatSD's default multiplier is 1.1 (within the
// 0.8-1.5 range) so standard text reads a touch larger than WhatPort's 1.0.

// MARK: - Store

@MainActor
public final class FontScaleStore: ObservableObject {
    public static let shared = FontScaleStore()

    /// Allowed multiplier range, exposed so the Settings slider can bind to it.
    public nonisolated static let range: ClosedRange<Double> = 0.8...1.5

    /// Default multiplier. Larger than WhatPort's 1.0 because WhatSD's panel is
    /// read at arm's length; tune via the Settings slider.
    public nonisolated static let defaultScale: Double = 1.1

    private enum Keys {
        static let fontSize = "app.whatsd.fontSize"
    }

    @Published public var fontSize: Double {
        didSet {
            let clamped = min(max(fontSize, Self.range.lowerBound), Self.range.upperBound)
            if clamped != fontSize { fontSize = clamped; return }
            guard fontSize != oldValue else { return }
            UserDefaults.standard.set(fontSize, forKey: Keys.fontSize)
        }
    }

    private init() {
        // Absent key -> defaultScale. double(forKey:) returns 0 when missing.
        let stored = UserDefaults.standard.double(forKey: Keys.fontSize)
        let raw = stored > 0 ? stored : Self.defaultScale
        fontSize = min(max(raw, Self.range.lowerBound), Self.range.upperBound)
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

// MARK: - Modifier

struct ScaledFontModifier: ViewModifier {
    @Environment(\.fontScale) private var scale
    let style: Font.TextStyle
    let design: Font.Design?
    let weight: Font.Weight?
    let monospaced: Bool

    func body(content: Content) -> some View {
        let size = Self.baseSize(for: style) * scale
        var font: Font = design != nil ? .system(size: size, design: design!) : .system(size: size)
        if let effectiveWeight = weight ?? Self.defaultWeight(for: style) {
            font = font.weight(effectiveWeight)
        }
        if monospaced { font = font.monospaced() }
        return content.font(font)
    }

    static func defaultWeight(for style: Font.TextStyle) -> Font.Weight? {
        style == .headline ? .semibold : nil
    }

    // Mirrors WhatPort's base sizes (macOS-ish system text styles).
    static func baseSize(for style: Font.TextStyle) -> Double {
        switch style {
        case .largeTitle: return 26
        case .title: return 22
        case .title2: return 17
        case .title3: return 15
        case .headline: return 13
        case .body: return 13
        case .callout: return 12
        case .subheadline: return 11
        case .footnote: return 10
        case .caption: return 10
        case .caption2: return 10
        @unknown default: return 13
        }
    }
}

extension View {
    /// Scaled replacement for `.font(_ style:)`. Responds to the font-size slider.
    public func scaledFont(
        _ style: Font.TextStyle,
        weight: Font.Weight? = nil,
        design: Font.Design? = nil,
        monospaced: Bool = false
    ) -> some View {
        modifier(ScaledFontModifier(style: style, design: design, weight: weight, monospaced: monospaced))
    }
}
