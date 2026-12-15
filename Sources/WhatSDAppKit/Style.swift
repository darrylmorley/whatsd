import SwiftUI
import AppKit

// The shared WhatSD look, from the WhatX design canvas ("WhatCable popover
// mockups", Option A and the window and settings artboards). Every screen
// takes its colours, shapes and controls from here, so the look is changed in
// one place. Colours have a light and a dark value and follow the system.

// MARK: - Colours

public enum Palette {
    private static func dynamic(_ light: NSColor, _ dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .vibrantDark]) != nil ? dark : light
        })
    }

    private static func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }

    public static let text = dynamic(rgb(0x1d1d1f), rgb(0xf5f5f7))
    public static let text2 = dynamic(rgb(0x5c5c63), rgb(0xa8a8b0))
    public static let separator = dynamic(rgb(0x000000, 0.08), rgb(0xffffff, 0.10))
    /// Neutral fill behind controls, nodes and icon groups.
    public static let fill = dynamic(rgb(0x787880, 0.12), rgb(0x767680, 0.26))
    public static let card = dynamic(rgb(0xffffff, 0.72), rgb(0xffffff, 0.06))
    public static let cardEdge = dynamic(rgb(0x000000, 0.05), rgb(0xffffff, 0.06))
    /// Window background (Pro and catalogue windows).
    public static let window = dynamic(rgb(0xf6f6f8), rgb(0x1e1e22))
    /// The popover glass tint from the canvas (laid over the system glass).
    /// Light is the canvas value, rgba(246,246,249,.74). Dark is not the
    /// canvas's rgba(36,36,40,.72): the dark system popover lifts what it
    /// shows by about 10 levels per channel (measured: raising the opacity
    /// barely moved it), so #1c1c20 at .85 lands on the canvas in live shots.
    /// Empirical: recheck with LivePopoverShots after a macOS update.
    public static let popoverGlass = dynamic(rgb(0xf6f6f9, 0.74), rgb(0x1c1c20, 0.85))
    /// Cards inside windows are solid white in light mode.
    public static let windowCard = dynamic(rgb(0xffffff), rgb(0xffffff, 0.05))

    public static let green = dynamic(rgb(0x1c7d36), rgb(0x3ddc63))
    public static let greenTint = dynamic(rgb(0x34c759, 0.16), rgb(0x30d158, 0.18))
    public static let orange = dynamic(rgb(0xb55a00), rgb(0xffa53a))
    public static let orangeTint = dynamic(rgb(0xff9500, 0.18), rgb(0xff9f0a, 0.20))
    public static let blue = dynamic(rgb(0x0a63c9), rgb(0x5aa9ff))
    public static let blueTint = dynamic(rgb(0x007aff, 0.13), rgb(0x0a84ff, 0.22))
    public static let purple = dynamic(rgb(0x7a3db8), rgb(0xcf86f5))
    public static let purpleTint = dynamic(rgb(0xaf52de, 0.14), rgb(0xbf5af2, 0.20))
    /// Errors and destructive actions. Not in the canvas; matched to its
    /// green and orange for weight.
    public static let red = dynamic(rgb(0xc4251b), rgb(0xff6961))
    /// Text and glyphs on a solid palette fill (blue, red, green, orange,
    /// purple): white in light mode, near-black in dark mode, where the
    /// fills are light enough that white is low contrast.
    public static let onFill = dynamic(rgb(0xffffff), rgb(0x1d1d1f))
    public static let redTint = dynamic(rgb(0xff3b30, 0.14), rgb(0xff453a, 0.20))
}

/// What a colour means, so screens pick a meaning, not a hex value.
public enum Tone: Sendable {
    case good, caution, danger, info, accent, neutral

    public var color: Color {
        switch self {
        case .good: return Palette.green
        case .caution: return Palette.orange
        case .danger: return Palette.red
        case .info: return Palette.blue
        case .accent: return Palette.purple
        case .neutral: return Palette.text2
        }
    }

    public var tint: Color {
        switch self {
        case .good: return Palette.greenTint
        case .caution: return Palette.orangeTint
        case .danger: return Palette.redTint
        case .info: return Palette.blueTint
        case .accent: return Palette.purpleTint
        case .neutral: return Palette.fill
        }
    }
}

// MARK: - Type

extension View {
    /// Text at a point size for the 1.0 text scale, scaled by the Text Size
    /// slider. Internal: views outside the style use `TypeRole` tokens.
    /// `tracking` is in em (a fraction of the font size), as in the guide's CSS.
    func styledFont(_ size: Double, weight: Font.Weight = .regular, tabular: Bool = false,
                    monospaced: Bool = false, tracking: Double = 0) -> some View {
        modifier(StyledFontModifier(size: size, weight: weight, tabular: tabular, monospaced: monospaced,
                                    tracking: tracking))
    }
}

struct StyledFontModifier: ViewModifier {
    @Environment(\.fontScale) private var scale
    let size: Double
    let weight: Font.Weight
    let tabular: Bool
    let monospaced: Bool
    let tracking: Double

    func body(content: Content) -> some View {
        let scaled = TypeScale.onScreen(size, scale: scale)
        let font = Font.system(size: scaled, weight: weight, design: monospaced ? .monospaced : .default)
        return content
            .font(tabular ? font.monospacedDigit() : font)
            .tracking(tracking * scaled)
    }
}

/// One step of the type ramp: size, weight and tracking (em).
public struct TypeSpec {
    public let size: Double
    public let weight: Font.Weight
    public let tracking: Double

    public init(_ size: Double, _ weight: Font.Weight, tracking: Double = 0) {
        self.size = size
        self.weight = weight
        self.tracking = tracking
    }
}

/// The WhatX family type scale: the one source of text sizes. Sizes are
/// points on screen at the default Text Size (1.0). Views use these tokens,
/// never a literal size.
public enum TypeRole {
    public static let hero = TypeSpec(44, .bold, tracking: -0.01)
    public static let largeTitle = TypeSpec(17, .semibold, tracking: -0.01)
    public static let title = TypeSpec(15, .semibold, tracking: -0.01)
    /// Tile values and key numbers; drawn with monospaced digits.
    public static let value = TypeSpec(14, .semibold, tracking: -0.01)
    public static let body = TypeSpec(13, .regular)
    public static let heading = TypeSpec(13, .semibold)
    public static let detail = TypeSpec(12, .regular)
    public static let small = TypeSpec(11, .regular)
    /// Uppercase labels (CAPACITY, GOOD FOR); callers uppercase the text.
    public static let caption = TypeSpec(10.5, .semibold, tracking: 0.04)
    public static let badge = TypeSpec(9.5, .bold)
}

/// The one scale formula: on screen = token size x the Text Size scale.
public enum TypeScale {
    public static func onScreen(_ size: Double, scale: Double) -> Double {
        size * scale
    }
}

extension View {
    /// A token, optionally at another weight (a medium row value, a semibold
    /// pill) without leaving the scale.
    public func styledFont(_ role: TypeSpec, weight: Font.Weight? = nil, tabular: Bool = false,
                           monospaced: Bool = false) -> some View {
        styledFont(role.size, weight: weight ?? role.weight, tabular: tabular, monospaced: monospaced,
                   tracking: role.tracking)
    }
}

// MARK: - Surfaces

extension View {
    /// A card: the canvas's translucent white panel with a hairline edge.
    public func wsCard(padding: CGFloat = 12, radius: CGFloat = 18, inWindow: Bool = false) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(inWindow ? Palette.windowCard : Palette.card, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Palette.cardEdge, lineWidth: 0.5))
    }

    /// A section of a card below a 0.5 pt rule: `gap` above the rule and
    /// 12 pt between the rule and the section (the canvas's section rhythm).
    public func wsSection(gap: CGFloat = 12) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            WSSeparator()
            self.padding(.top, 12)
        }
        .padding(.top, gap)
    }

    /// A tinted panel for one tone (a notice, a highlighted value).
    public func wsTinted(_ tone: Tone, padding: CGFloat = 12, radius: CGFloat = 12) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tone.tint, in: RoundedRectangle(cornerRadius: radius))
    }

    /// The background of a panel inside a window: solid card, radius 14,
    /// hairline edge. Callers set their own padding.
    public func wsWindowCardBackground(radius: CGFloat = 14) -> some View {
        self
            .background(Palette.windowCard, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Palette.cardEdge, lineWidth: 0.5))
    }

    /// The popover's surface. On macOS 26 the NSPopover already draws Liquid
    /// Glass and its corner, so this adds only the glass tint
    /// (Palette.popoverGlass, calibrated on macOS 27.2 live shots); a second glass layer
    /// made dark mode greyer than the canvas in live shots. Below 26 it is
    /// the regular material, as before.
    /// NSPopover draws glass only when the app is built with the macOS 26
    /// SDK (Swift 6.2); an older toolchain keeps the material.
    @ViewBuilder
    public func wsPopoverSurface() -> some View {
        #if compiler(>=6.2)
        if PopoverSurface.current == .glass {
            self.background(Palette.popoverGlass)
        } else {
            self.background(.regularMaterial)
        }
        #else
        self.background(.regularMaterial)
        #endif
    }

    /// A window's background.
    public func wsWindowBackground() -> some View {
        background(Palette.window)
    }
}

/// Which surface the popover uses, by macOS major version.
public enum PopoverSurface: Equatable {
    case glass, material

    public static func kind(osMajor: Int) -> PopoverSurface { osMajor >= 26 ? .glass : .material }
    public static var current: PopoverSurface {
        kind(osMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
    }
}

/// A hairline separator in the canvas colour: horizontal by default,
/// vertical between side-by-side panes.
public struct WSSeparator: View {
    let vertical: Bool
    public init(vertical: Bool = false) { self.vertical = vertical }
    public var body: some View {
        Rectangle().fill(Palette.separator)
            .frame(width: vertical ? 0.5 : nil, height: vertical ? nil : 0.5)
    }
}

// MARK: - Icons, tiles and pills

/// A square icon tile tinted by tone (36 pt, radius 10).
public struct WSTile: View {
    let systemImage: String
    let tone: Tone
    var size: CGFloat = 36

    public init(systemImage: String, tone: Tone, size: CGFloat = 36) {
        self.systemImage = systemImage
        self.tone = tone
        self.size = size
    }

    public var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: size * 0.47, weight: .medium))
            .foregroundStyle(tone.color)
            .frame(width: size, height: size)
            .background(tone.tint, in: RoundedRectangle(cornerRadius: size * 0.28))
            .accessibilityHidden(true)
    }
}

/// A status pill: icon and text on the tone's tint.
public struct WSPill: View {
    let text: String
    let systemImage: String?
    let tone: Tone

    public init(_ text: String, systemImage: String? = nil, tone: Tone) {
        self.text = text
        self.systemImage = systemImage
        self.tone = tone
    }

    public var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).font(.system(size: 10, weight: .bold)) }
            Text(text)
        }
        .styledFont(TypeRole.small, weight: .semibold)
        .foregroundStyle(tone.color)
        .padding(.horizontal, 9)
        .frame(minHeight: 22)
        .background(tone.tint, in: Capsule())
        .fixedSize()
    }
}

/// A printed-grade chip ("U3", "V30"): outlined, like the badge on the label.
public struct WSGradeChip: View {
    let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View {
        Text(text)
            .styledFont(TypeRole.small, weight: .bold, tabular: true)
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 5)
            .frame(minHeight: 18)
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Palette.text, lineWidth: 1.5))
            .fixedSize()
    }
}

/// The small "PRO" tag.
public struct WSProTag: View {
    public init() {}
    public var body: some View {
        Text("PRO")
            .styledFont(TypeRole.badge)
            .tracking(0.4)
            .foregroundStyle(Palette.blue)
            .padding(.horizontal, 5)
            .frame(height: 16)
            .background(Palette.blueTint, in: RoundedRectangle(cornerRadius: 5))
    }
}

/// An uppercase section label (caption token, secondary).
public struct WSLabel: View {
    let text: String
    public init(_ text: String) { self.text = text }
    public var body: some View {
        Text(text.uppercased())
            .styledFont(TypeRole.caption)
            .foregroundStyle(Palette.text2)
    }
}

/// A line of guidance or explanation with a leading icon.
public struct WSInfoLine: View {
    let text: String
    let systemImage: String
    let tone: Tone
    let textTone: Tone?

    /// `textTone` colours the text too (for warnings); nil keeps it secondary.
    public init(_ text: String, systemImage: String, tone: Tone, textTone: Tone? = nil) {
        self.text = text
        self.systemImage = systemImage
        self.tone = tone
        self.textTone = textTone
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tone.color)
                .frame(width: 15)
            Text(text)
                .styledFont(TypeRole.detail)
                .foregroundStyle(textTone?.color ?? Palette.text2)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Nodes

/// One stat tile: label, value, sub-line (radius 12, neutral fill). A
/// missing value is idle: "Unknown" in regular grey, no fill, a 1 pt
/// separator outline.
public struct WSNode: View {
    let label: String
    let value: String?
    let sub: String?
    let highlighted: Bool

    public init(_ label: String, value: String?, sub: String? = nil, highlighted: Bool = false) {
        self.label = label
        self.value = value
        self.sub = sub
        self.highlighted = highlighted
    }

    /// Nil or empty counts as missing.
    public var isIdle: Bool { value?.isEmpty ?? true }
    public var displayValue: String { isIdle ? "Unknown" : value ?? "" }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .styledFont(TypeRole.caption)
                .foregroundStyle(highlighted ? Palette.blue : Palette.text2)
                .lineLimit(1)
            Text(displayValue)
                .styledFont(TypeRole.value.size, weight: isIdle ? .regular : TypeRole.value.weight,
                            tabular: true, tracking: TypeRole.value.tracking)
                .foregroundStyle(isIdle ? Palette.text2 : Palette.text)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            if let sub {
                Text(sub).styledFont(TypeRole.detail, tabular: true).foregroundStyle(Palette.text2).lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(isIdle ? .clear : (highlighted ? Palette.blueTint : Palette.fill), in: shape)
        .overlay(shape.strokeBorder(highlighted ? Palette.blue : (isIdle ? Palette.separator : .clear),
                                    lineWidth: highlighted ? 1.5 : 1))
    }
}

/// Stat tiles side by side, equal widths, 6 pt apart. When they cannot sit
/// side by side at full size (a large Text Size), they stack full width
/// instead of shrinking or cutting off their text.
public struct WSNodeRow: View {
    let nodes: [WSNode]
    public init(_ nodes: [WSNode]) { self.nodes = nodes }
    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 6) { tiles }
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) { tiles }
        }
    }

    private var tiles: some View {
        ForEach(Array(nodes.enumerated()), id: \.offset) { _, node in node }
    }
}

extension View {
    /// The label column of a label-value row: a fixed width at the default
    /// Text Size that grows with the slider, so labels never wrap or clip.
    public func wsLabelColumn(_ width: CGFloat) -> some View {
        modifier(LabelColumnModifier(width: width))
    }
}

private struct LabelColumnModifier: ViewModifier {
    @Environment(\.fontScale) private var scale
    let width: CGFloat
    func body(content: Content) -> some View {
        content.frame(width: TypeScale.onScreen(width, scale: scale), alignment: .leading)
    }
}

/// A label-value row (the canvas's detail rows): 13 pt, hairlines between
/// rows only, so the first row of a group has none above it.
public struct WSDetailRow: View {
    let label: String
    let value: String
    let monospaced: Bool
    let first: Bool

    public init(_ label: String, _ value: String, monospaced: Bool = false, first: Bool = false) {
        self.label = label
        self.value = value
        self.monospaced = monospaced
        self.first = first
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !first { WSSeparator() }
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                Text(label).styledFont(TypeRole.body).foregroundStyle(Palette.text2).fixedSize()
                Spacer(minLength: 8)
                valueText
                    .foregroundStyle(Palette.text)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 9)
        }
    }

    @ViewBuilder
    private var valueText: some View {
        if monospaced {
            Text(value).styledFont(TypeRole.detail, monospaced: true)
        } else {
            Text(value).styledFont(TypeRole.body, weight: .medium, tabular: true)
        }
    }
}

// MARK: - Grouped settings rows

/// A grouped list (Settings): a card whose rows are split by hairlines.
public struct WSGroup<Content: View>: View {
    let title: String?
    let content: Content

    public init(_ title: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Text(title).styledFont(TypeRole.heading).foregroundStyle(Palette.text).padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.cardEdge, lineWidth: 0.5))
        }
    }
}

/// One row of a group: a title, an optional description, and a control.
public struct WSGroupRow<Trailing: View>: View {
    let title: String
    let detail: String?
    let first: Bool
    let trailing: Trailing

    public init(_ title: String, detail: String? = nil, first: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.detail = detail
        self.first = first
        self.trailing = trailing()
    }

    public var body: some View {
        VStack(spacing: 0) {
            if !first { WSSeparator() }
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).styledFont(TypeRole.body).foregroundStyle(Palette.text)
                    if let detail {
                        Text(detail).styledFont(TypeRole.detail).foregroundStyle(Palette.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                trailing
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 40)
        }
    }
}

// MARK: - Buttons

/// The canvas's capsule buttons.
public struct WSButtonStyle: ButtonStyle {
    public enum Kind {
        case standard, primary, destructive, quiet
        /// Filled with a colour: shows "disabled" by turning grey.
        var isFilled: Bool { self == .primary || self == .destructive }
    }
    let kind: Kind
    var fullWidth = false

    public init(_ kind: Kind = .standard, fullWidth: Bool = false) {
        self.kind = kind
        self.fullWidth = fullWidth
    }

    public func makeBody(configuration: Configuration) -> some View {
        WSButtonBody(configuration: configuration, kind: kind, fullWidth: fullWidth)
    }

    /// Text and fill for a kind. A disabled filled button (primary,
    /// destructive) turns grey rather than a faded colour.
    static func colors(_ kind: Kind, enabled: Bool) -> (foreground: Color, background: Color) {
        if !enabled, kind.isFilled { return (Palette.text2, Palette.fill) }
        switch kind {
        case .standard: return (Palette.text, Palette.fill)
        case .primary: return (Palette.onFill, Palette.blue)
        case .destructive: return (Palette.onFill, Palette.red)
        case .quiet: return (Palette.text2, .clear)
        }
    }
}

private struct WSButtonBody: View {
    let configuration: ButtonStyle.Configuration
    let kind: WSButtonStyle.Kind
    let fullWidth: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .styledFont(TypeRole.detail, weight: .medium)
            .foregroundStyle(colors.foreground)
            .padding(.horizontal, kind == .quiet ? 4 : 12)
            .frame(maxWidth: fullWidth ? .infinity : nil, minHeight: 28, alignment: fullWidth ? .leading : .center)
            .background(colors.background, in: Capsule())
            .contentShape(Capsule())
            .opacity(opacity)
    }

    private var colors: (foreground: Color, background: Color) {
        WSButtonStyle.colors(kind, enabled: isEnabled)
    }

    /// Filled buttons show "disabled" by turning grey; the others fade.
    private var opacity: Double {
        if !isEnabled { return kind.isFilled ? 1 : 0.45 }
        return configuration.isPressed ? 0.7 : 1
    }
}

/// A round 28 pt icon button.
public struct WSIconButtonStyle: ButtonStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        WSIconButtonBody(configuration: configuration)
    }
}

private struct WSIconButtonBody: View {
    let configuration: ButtonStyle.Configuration
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(Palette.text)
            .frame(width: 28, height: 28)
            .background(hovering || configuration.isPressed ? Palette.fill : .clear, in: Circle())
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(WSMotion.hover(reduceMotion), value: hovering)
    }
}

/// A thin capacity bar: a rounded neutral track with the used share
/// filled. Blue normally, the caution colour once `cautionFrom` of it is
/// used. Changes animate unless Reduce Motion is on.
public struct WSMeter: View {
    let fraction: Double
    let accessibilityText: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public static let height: CGFloat = 6
    /// Nearly full: 90% used or more.
    public static let cautionFrom = 0.9

    public init(fraction: Double, accessibilityText: String) {
        self.fraction = fraction
        self.accessibilityText = accessibilityText
    }

    /// The accessibility text, with the caution state spoken.
    public static func spokenText(_ text: String, fraction: Double) -> String {
        tone(for: fraction) == .caution ? "\(text), nearly full" : text
    }

    public static func tone(for fraction: Double) -> Tone {
        fraction >= cautionFrom ? .caution : .info
    }

    /// The filled width: the share of `total`, but never thinner than the
    /// bar is tall when anything is used, so a tiny share still shows.
    public static func fillWidth(fraction: Double, total: CGFloat) -> CGFloat {
        let share = min(max(fraction, 0), 1)
        guard share > 0 else { return 0 }
        return min(max(total * share, height), total)
    }

    public var body: some View {
        GeometryReader { geo in
            Capsule().fill(Palette.fill)
                .overlay(alignment: .leading) {
                    Capsule().fill(Self.tone(for: fraction).color)
                        .frame(width: Self.fillWidth(fraction: fraction, total: geo.size.width))
                }
        }
        .frame(height: Self.height)
        .animation(WSMotion.meter(reduceMotion), value: fraction)
        .accessibilityElement()
        .accessibilityLabel(Self.spokenText(accessibilityText, fraction: fraction))
    }
}

/// The family's motion: hover fills fade in over 0.18 s, pressed rows scale
/// to 0.98. Reduce Motion turns both off (fills change at once, no scale).
public enum WSMotion {
    public static func hover(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.18)
    }

    /// A meter moving to a new value.
    public static func meter(_ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.35)
    }

    public static func pressedScale(_ pressed: Bool, reduceMotion: Bool) -> CGFloat {
        pressed && !reduceMotion ? 0.98 : 1
    }
}

extension ButtonStyle where Self == WSButtonStyle {
    public static var ws: WSButtonStyle { WSButtonStyle() }
    public static func ws(_ kind: WSButtonStyle.Kind, fullWidth: Bool = false) -> WSButtonStyle {
        WSButtonStyle(kind, fullWidth: fullWidth)
    }
}

extension ButtonStyle where Self == WSIconButtonStyle {
    public static var wsIcon: WSIconButtonStyle { WSIconButtonStyle() }
}

/// A menu-style row (the popover footer): 34 pt high, 10 pt padding, radius 9,
/// the neutral fill on hover.
/// The icon at the start of a menu-style row (the popover footer): 13 pt at
/// Text Size 1.0, scaled with it, in a 16 pt slot so labels line up.
public struct WSRowIcon: View {
    let systemImage: String
    @Environment(\.fontScale) private var scale

    public static let size: Double = 13
    public static let slot: Double = 16

    public init(_ systemImage: String) { self.systemImage = systemImage }

    /// The glyph size on screen at a Text Size.
    public static func pointSize(scale: Double) -> Double { TypeScale.onScreen(size, scale: scale) }

    public var body: some View {
        let slot = TypeScale.onScreen(Self.slot, scale: scale)
        Image(systemName: systemImage)
            .font(.system(size: Self.pointSize(scale: scale), weight: .medium))
            .foregroundStyle(Palette.text2)
            .frame(width: slot, height: slot)
    }
}

public struct WSRowButtonStyle: ButtonStyle {
    /// Horizontal padding inside a row, for views overlaid on the row's edge.
    public static let horizontalInset: CGFloat = 10
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        WSRowButtonBody(configuration: configuration)
    }
}

private struct WSRowButtonBody: View {
    let configuration: ButtonStyle.Configuration
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        configuration.label
            .foregroundStyle(Palette.text)
            .padding(.horizontal, WSRowButtonStyle.horizontalInset)
            .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading)
            .background(hovering || configuration.isPressed ? Palette.fill : .clear,
                        in: RoundedRectangle(cornerRadius: 9))
            .contentShape(RoundedRectangle(cornerRadius: 9))
            .scaleEffect(WSMotion.pressedScale(configuration.isPressed, reduceMotion: reduceMotion))
            .onHover { hovering = $0 }
            .animation(WSMotion.hover(reduceMotion), value: hovering)
            .animation(WSMotion.hover(reduceMotion), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == WSRowButtonStyle {
    public static var wsRow: WSRowButtonStyle { WSRowButtonStyle() }
}

/// Icon buttons grouped in a capsule (the popover header).
public struct WSIconGroup<Content: View>: View {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }
    public var body: some View {
        HStack(spacing: 2) { content }
            .padding(3)
            .background(Palette.fill, in: Capsule())
    }
}

public extension View {
    /// Pointing-hand cursor on hover, for clickable views SwiftUI doesn't mark (pointerStyle needs macOS 15; the minimum is 14).
    func wsPointingHand() -> some View {
        modifier(WSPointingHand())
    }
}

/// Pushes the cursor once on hover-in and pops only what it pushed: on
/// hover-out, or on disappear (SwiftUI sends no hover-out for a view removed
/// while hovered, such as a PRO badge hidden by activation).
private struct WSPointingHand: ViewModifier {
    @State private var pushed = false
    func body(content: Content) -> some View {
        content
            .onHover { inside in
                if inside, !pushed { NSCursor.pointingHand.push(); pushed = true }
                if !inside, pushed { NSCursor.pop(); pushed = false }
            }
            .onDisappear {
                if pushed { NSCursor.pop(); pushed = false }
            }
    }
}
