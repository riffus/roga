import AppKit

/// Which of a theme's colors a branch takes wherever it shows: the color of its
/// line in the graph, or a faint version of it while no remote has the branch
/// (decision 200).
public struct BranchTint: Hashable, Sendable {
    /// The color of its line, from `LaneLayout`. Nil is Roga's gray, for what
    /// isn't a branch here, such as a detached `HEAD`, and for a branch whose
    /// commit history hasn't reached yet.
    public var lane: Int?
    public var isFaint: Bool

    public init(lane: Int?, isFaint: Bool = false) {
        self.lane = lane
        self.isFaint = isFaint
    }

    public static let gray = BranchTint(lane: nil)
}

/// What a branch is drawn in (decision 200).
public struct BranchColor: Sendable {
    /// Its icon in the refs card and the title row, and the ring around the
    /// commit `HEAD` is on. While a remote has the branch, it's its line's
    /// color.
    public let mark: ThemeColor
    /// The edge of an outlined badge.
    public let edge: ThemeColor
    /// The name on an outlined badge, deep enough to read as text.
    public let text: ThemeColor
    /// What fills the badge and the name of the branch checked out here.
    public let fill: ThemeColor
    /// Text on that fill.
    public let onFill: ThemeColor
    /// The mark of a remote on that fill whose branch nothing here tracks: the
    /// text's color, faded as far as 3:1 allows (decision 201).
    public let quietOnFill: ThemeColor

    init(mark: ThemeColor, edge: ThemeColor, text: ThemeColor, fill: ThemeColor, onFill: ThemeColor) {
        self.mark = mark
        self.edge = edge
        self.text = text
        self.fill = fill
        self.onFill = onFill
        func quiet(_ color: NSColor, on fill: NSColor) -> NSColor {
            stride(from: 0.6, to: 1, by: 0.01).lazy.map { color.mixed($0, over: fill) }.first { $0.contrast(with: fill) >= 3 } ?? color
        }
        quietOnFill = ThemeColor(light: quiet(onFill.light, on: fill.light), dark: quiet(onFill.dark, on: fill.dark))
    }

    /// What fills an outlined badge, whatever's behind the row.
    public static let outlinedFill = ThemeColor(srgb: 0xFFFFFF, 0x2A2A29)

    /// Roga's own grays, the same in every theme: the gray of a row's icons for
    /// marks, ink for an outlined badge's name, and a deeper gray for a fill.
    static let gray = BranchColor(
        mark: ThemeColor(srgb: 0x76766F, 0xA9A9A3),
        edge: ThemeColor(srgb: 0xBDBDB8, 0x62625C),
        text: ThemeColor(srgb: 0x1F1F1E, 0xECECEA),
        fill: ThemeColor(srgb: 0x5C5C58, 0xA9A9A3),
        onFill: ThemeColor(srgb: 0xFFFFFF, 0x272822)
    )

    /// The same color for a branch that's only here: a faint edge, a name that's
    /// a little faded, and checked out, a pale fill under its name in color. A
    /// name fades, and a fill gets stronger, only as far as the name still
    /// clears 4.5:1.
    fileprivate var faint: BranchColor {
        func mixed(_ color: ThemeColor, light: CGFloat, dark: CGFloat) -> ThemeColor {
            ThemeColor(light: color.light.mixed(light, over: Self.outlinedFill.light), dark: color.dark.mixed(dark, over: Self.outlinedFill.dark))
        }
        func name(_ text: NSColor, from share: CGFloat, over surface: NSColor) -> NSColor {
            stride(from: share, to: 1, by: 0.01).lazy.map { text.mixed($0, over: surface) }.first { $0.contrast(with: surface) >= 4.5 } ?? text
        }
        func fill(_ mark: NSColor, from share: CGFloat, under text: NSColor, over surface: NSColor) -> NSColor {
            stride(from: share, to: 0, by: -0.01).lazy.map { mark.mixed($0, over: surface) }.first { text.contrast(with: $0) >= 4.5 } ?? surface
        }
        let surface = Self.outlinedFill
        return BranchColor(
            mark: mixed(mark, light: 0.88, dark: 0.75),
            edge: mixed(mark, light: 0.45, dark: 0.45),
            text: ThemeColor(light: name(text.light, from: 0.9, over: surface.light), dark: name(text.dark, from: 0.86, over: surface.dark)),
            fill: ThemeColor(
                light: fill(mark.light, from: 0.12, under: text.light, over: surface.light),
                dark: fill(mark.dark, from: 0.22, under: text.dark, over: surface.dark)
            ),
            onFill: text
        )
    }
}

/// The colors of a branch on one of the graph's lines, while a remote has it and
/// while none does.
public struct BranchColors: Sendable {
    public let pushed: BranchColor
    public let faint: BranchColor

    private init(_ pushed: BranchColor) {
        self.pushed = pushed
        faint = pushed.faint
    }

    /// The line's color, one for a name and one for a fill, in sRGB, which
    /// Monokai's are. Text on the fill is white, or Monokai's background in dark
    /// mode.
    init(srgb light: Int, _ dark: Int, text lightText: Int, _ darkText: Int, fill lightFill: Int, _ darkFill: Int) {
        let mark = ThemeColor(srgb: light, dark)
        self.init(BranchColor(
            mark: mark,
            edge: mark,
            text: ThemeColor(srgb: lightText, darkText),
            fill: ThemeColor(srgb: lightFill, darkFill),
            onFill: ThemeColor(srgb: 0xFFFFFF, 0x272822)
        ))
    }

    /// The same in Display P3, which Xcode's are, where a name and a fill share
    /// a deeper color in light mode, and everything in dark mode is the line's,
    /// except a name that needs to be lighter.
    init(p3 light: Int, _ dark: Int, deep: Int, text darkText: Int? = nil) {
        let mark = ThemeColor(p3: light, dark)
        self.init(BranchColor(
            mark: mark,
            edge: mark,
            text: ThemeColor(p3: deep, darkText ?? dark),
            fill: ThemeColor(p3: deep, dark),
            onFill: ThemeColor(srgb: 0xFFFFFF, 0x1C1C1C)
        ))
    }
}

private extension NSColor {
    /// What this color looks like over another at an opacity of `share`, as a
    /// color of its own, so that it's the same on a selected row.
    func mixed(_ share: CGFloat, over surface: NSColor) -> NSColor {
        guard let surface = surface.usingColorSpace(colorSpace) else { return self }
        func mix(_ channel: KeyPath<NSColor, CGFloat>) -> CGFloat {
            self[keyPath: channel] * share + surface[keyPath: channel] * (1 - share)
        }
        let components = [mix(\.redComponent), mix(\.greenComponent), mix(\.blueComponent), 1]
        return NSColor(colorSpace: colorSpace, components: components, count: components.count)
    }

    /// How far apart two colors are in lightness, as WCAG measures it, from 1
    /// to 21.
    func contrast(with other: NSColor) -> CGFloat {
        let (first, second) = (luminance, other.luminance)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    private var luminance: CGFloat {
        guard let color = usingColorSpace(.extendedSRGB) else { return 0 }
        func linear(_ value: CGFloat) -> CGFloat {
            let magnitude = abs(value)
            let linear = magnitude <= 0.04045 ? magnitude / 12.92 : pow((magnitude + 0.055) / 1.055, 2.4)
            return value < 0 ? -linear : linear
        }
        return 0.2126 * linear(color.redComponent) + 0.7152 * linear(color.greenComponent) + 0.0722 * linear(color.blueComponent)
    }
}
