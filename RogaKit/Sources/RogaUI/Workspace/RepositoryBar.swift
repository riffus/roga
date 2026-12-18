import AgentHooks
import AppKit
import GitCore
import IconUI
import MenuUI
import SwiftUI
import TooltipUI

/// The repository the window shows, at the start of the row along its top: its
/// name, which opens a menu of its worktrees, the branch on screen in a wide
/// window (decision 189), and how many of its agents are waiting, stopped and
/// finished (decisions 176 and 187).
///
/// It works out what agents are doing in its own body, so that a mark changing
/// redraws this rather than the whole window. While one waits, it also
/// redraws as that agent reaches another minute, so that the tooltips say for how
/// long.
struct RepositoryBar: View {
    let repository: ListedRepository
    /// The folder of the worktree the window shows.
    let shown: String
    /// The model of the worktree on screen, once its repository is open.
    let model: RepositoryModel?
    let monitor: AgentMonitor
    let list: RepositoryList
    let actions: WorktreeActions
    /// The new worktree asked for in this window, until it has a name.
    @Binding var newWorktree: NewWorktreeRequest?
    /// Makes it, from the worktree it starts from and the name given.
    ///
    /// - Returns: What git said if it refused, which the card shows.
    let create: (WorktreeSelection, String) async -> String?
    /// The branch, after the name, unless it has a row of its own.
    var branch: TitleRowBranch?
    /// Whether it counts agents. It follows the sidebar's marks, so that
    /// turning agents off hides them here too.
    var marks = AgentMarksSetting()
    /// The terminal the menu on the repository's name names.
    @AppStorage(TerminalApp.key) private var terminal = TerminalApp.terminal

    var body: some View {
        let counts = counts
        HStack(spacing: 3) {
            name
                .layoutPriority(1)
            if let branch {
                divider
                branch
                    .layoutPriority(1)
                    // What's on screen of one worktree isn't the next one's.
                    .id(shown)
            }
            if !counts.isEmpty {
                divider
                TimelineView(WholeMinutes(of: counts.flatMap(\.places).map(\.summary))) { context in
                    // The words go when they don't all fit, and the marks with
                    // their numbers stay.
                    ViewThatFits(in: .horizontal) {
                        buttons(counts, showsWords: true, now: context.date)
                        buttons(counts, showsWords: false, now: context.date)
                    }
                }
            }
        }
        .background { newWorktreeAtRow }
    }

    private var divider: some View {
        Rectangle()
            .fill(Palette.separator)
            .frame(width: 1, height: 16)
            .padding(.horizontal, 5)
            .accessibilityHidden(true)
    }

    // MARK: The repository's name

    private var name: some View {
        RepositoryNameButton(
            name: repository.name,
            help: repository.path,
            worktrees: { worktreeMenu },
            repositoryMenu: { actions.menuForRepository(terminal: terminal.installedOrTerminal) }
        )
        // Opened from the menu rather than by a press, so a press on the name
        // closes it and opens the menu.
        .cardPopover(isPresented: isAsking(atRow: false), takesKeys: true, opensOnPress: false) { newWorktreeForm }
    }

    /// Every worktree, with what's going on in each, and then what makes
    /// another (decision 176).
    private var worktreeMenu: [RefMenu.Entry] {
        WorktreeMenu.entries(
            for: WorktreeMenu.facts(of: repository, shown: shown, model: model, agents: marks.monitor(monitor), in: list),
            shown: shown,
            isJJ: repository.makesJJWorkspaces,
            show: actions.show,
            menu: { actions.menu(forWorktree: $0, terminal: terminal.installedOrTerminal) },
            newWorktree: { actions.newWorktree($0, nil) }
        )
    }

    // MARK: A new worktree

    /// Whether the card for a new worktree shows, under the repository's name or
    /// beside the row whose menu asked for it (decision 83).
    private func isAsking(atRow: Bool) -> Binding<Bool> {
        Binding {
            newWorktree.map { ($0.place != nil) == atRow } ?? false
        } set: { isPresented in
            if !isPresented, newWorktree.map({ ($0.place != nil) == atRow }) == true { newWorktree = nil }
        }
    }

    private var newWorktreeAtRow: some View {
        AnchoredCard(isPresented: isAsking(atRow: true), place: newWorktree?.place, takesKeys: true) { newWorktreeForm }
    }

    @ViewBuilder private var newWorktreeForm: some View {
        if let start = newWorktree?.start, let worktree = repository.worktrees.first(where: { $0.path == start.worktree }) {
            NewWorktreePopover(start: NewWorktreePopover.start(of: worktree), workspaceStart: repository.workspaceStart(from: worktree)) { name in
                await create(start, name)
            } close: {
                newWorktree = nil
            }
        }
    }

    // MARK: Its agents

    /// How many agents are in each state, in the worktrees the window can
    /// show.
    var counts: [AgentCount] {
        marks.monitor(monitor)?.counts(forWorktrees: repository.worktrees.filter { !$0.isBare && !$0.isPrunable }.map(\.path), in: list) ?? []
    }

    private func buttons(_ counts: [AgentCount], showsWords: Bool, now: Date) -> some View {
        HStack(spacing: 3) {
            ForEach(counts) { count in
                let help = count.help(now: now) { path in
                    repository.worktrees.first { $0.path == path }?.title ?? path
                }
                let destination = count.destination(from: model?.selectedChanges.isSelected == true ? shown : nil)
                AgentCountButton(
                    count: count,
                    showsWords: showsWords,
                    help: help,
                    animation: HouseWindowAnimation.forRepository(repository.folderName, on: now),
                    action: destination.map { worktree in { go(to: worktree) } }
                )
            }
        }
        .fixedSize()
    }

    /// Goes to a worktree's row in history.
    private func go(to worktree: String) {
        // Another worktree's row is selected as it shows.
        if worktree == shown { model?.goToWorkingTreeRow() } else { actions.show(worktree) }
    }
}

/// The repository's name, whose menu lists its worktrees. A right-click opens
/// the repository's own menu instead.
private struct RepositoryNameButton: View {
    let name: String
    let help: String
    let worktrees: () -> [RefMenu.Entry]
    let repositoryMenu: () -> [RefMenu.Entry]
    @State private var isHovering = false
    @State private var opener = RefMenuOpener()

    var body: some View {
        HStack(spacing: 7) {
            Icon.repository.image
                .font(.system(size: 15))
                .foregroundStyle(.secondary)
                .frame(width: 18, height: 18)
            FadingText(name)
                .font(.system(size: 13, weight: .semibold))
                .frame(minWidth: Self.shortestWidth(name))
            Icon.chevronDown.image
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .titleRowButton(isHovering: isHovering)
        .overlay { RefMenuArea(entries: [], opensOnClick: true, opener: opener, entriesOnOpen: worktrees, contextEntries: repositoryMenu) }
        .onHover { isHovering = $0 }
        .tooltip(help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Repository \(name)")
        .accessibilityHint("Lists its worktrees")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { opener.open() }
        .accessibilityActions { refMenuActions(repositoryMenu()) }
    }

    /// How narrow the name can get: all of a short one, and otherwise about six
    /// letters, with what's cut off fading out (decision 51).
    private static func shortestWidth(_ name: String) -> CGFloat {
        let width = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 13, weight: .semibold)]).width.rounded(.up)
        return min(width, 52)
    }
}

/// How many agents are in a state, after that state's mark. A click goes to the
/// row of the one that has been in it longest. With nowhere to go, it's only
/// words, and doesn't light up under the pointer (decision 187).
private struct AgentCountButton: View {
    let count: AgentCount
    let showsWords: Bool
    let help: String
    let animation: HouseWindowAnimation
    /// Goes to the row, or nil when the window is already there.
    let action: (() -> Void)?
    @State private var isHovering = false

    var body: some View {
        Group {
            if let action {
                Button(action: action) { label }
                    .buttonStyle(.plain)
            } else {
                label
                    .accessibilityElement(children: .ignore)
            }
        }
        // Outside both, so that the gray comes back under a pointer that
        // stays, once there's somewhere to go again.
        .onHover { isHovering = $0 }
        .tooltip(help)
        .accessibilityLabel(count.words)
        .accessibilityValue(help)
    }

    private var label: some View {
        HStack(spacing: 6) {
            AgentLineMark(mark: mark, animation: animation)
            Text(showsWords ? count.words : count.agents.formatted())
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(tone)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .titleRowButton(isHovering: isHovering && action != nil)
    }

    private var mark: AgentLine.Mark {
        switch count.state {
        case .waiting: .agent(count.places.first?.summary.state ?? .waiting(.permission))
        case .stopped: .failed
        case .finished: .agent(.finished)
        }
    }

    /// In the mark's color for what needs someone, as in the worktree's row.
    private var tone: AnyShapeStyle {
        switch count.state {
        case .waiting: AnyShapeStyle(AgentColors.warn)
        case .stopped: AnyShapeStyle(Palette.red)
        case .finished: AnyShapeStyle(.primary)
        }
    }
}

private extension View {
    /// The shape of what's clicked in the row along the top of the window, which
    /// fills with gray under the pointer.
    func titleRowButton(isHovering: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        return frame(height: 32)
            .background { if isHovering { shape.fill(Palette.hover) } }
            .contentShape(shape)
    }
}
