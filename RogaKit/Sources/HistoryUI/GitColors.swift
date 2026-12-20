import AppKit
import ThemeUI

/// The colors of the graph, of branches, and of what git says has changed, which
/// are the color theme's (decisions 27 and 71). Each is always the current
/// theme's, in either appearance, so a view that keeps one only has to draw again
/// when the theme changes. They're fixed rather than system colors, so they don't
/// follow the accent color.
public enum GitColors {
    /// The colors of the graph's lines, one for each of `LaneLayout.colors`.
    public static let lanes: [NSColor] = ColorTheme.monokai.colors.branches.indices.map { lane in
        ColorTheme.following { $0.branches[lane].pushed.mark }
    }

    /// What a branch is drawn in (decision 200), as `BranchColor` has it.
    public struct Branch: Sendable {
        public let mark: NSColor
        public let edge: NSColor
        public let text: NSColor
        public let fill: NSColor
        public let onFill: NSColor
    }

    private static let branches = colors(isFaint: false)
    private static let faintBranches = colors(isFaint: true)
    private static let gray = colors(of: .gray)

    private static func colors(isFaint: Bool) -> [Branch] {
        lanes.indices.map { colors(of: BranchTint(lane: $0, isFaint: isFaint)) }
    }

    private static func colors(of tint: BranchTint) -> Branch {
        func following(_ part: @escaping @Sendable (BranchColor) -> ThemeColor) -> NSColor {
            ColorTheme.following { part($0.branch(tint)) }
        }
        return Branch(mark: following(\.mark), edge: following(\.edge), text: following(\.text), fill: following(\.fill), onFill: following(\.onFill))
    }

    /// The colors of a branch.
    public static func branch(_ tint: BranchTint) -> Branch {
        guard let lane = tint.lane else { return gray }
        return tint.isFaint ? faintBranches[lane % lanes.count] : branches[lane % lanes.count]
    }

    /// A remote's cloud, which says a remote has the branch and leaves color to
    /// the branch (decision 200): ink where a branch here tracks the remote's,
    /// and gray where none does.
    public static func cloud(isTracked: Bool) -> NSColor {
        isTracked ? ink : gray.mark
    }

    private static let ink = color(light: 0x1F1F1E, dark: 0xECECEA)

    /// The tip of the branch being pulled in a pull's dialog, and `HEAD` in the
    /// first run's lane, which are pictures of no branch in particular.
    public static let current = ColorTheme.following(\.current)

    /// What was added, and commits ahead of the upstream.
    public static let green = ColorTheme.following(\.added)
    /// What was removed, and commits behind the upstream.
    public static let red = ColorTheme.following(\.removed)
    /// What was moved or copied.
    public static let blue = ColorTheme.following(\.moved)

    /// A color for each appearance, from its hex values, which is the same in
    /// every theme.
    static func color(light: Int, dark: Int) -> NSColor {
        ThemeColor(light: .srgb(light), dark: .srgb(dark)).color
    }
}
