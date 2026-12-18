import AppKit
import IconUI
import MenuUI
import SwiftUI

/// What an agent is doing in a worktree, after how many files are uncommitted
/// in the worktree's row at the top of history (decision 181): a thin line, the
/// sidebar's mark, what the agent said, with a light running through it while
/// it works (decision 100), and how long the agent has been at it. With nothing
/// uncommitted the row starts with the mark (decision 188).
///
/// It reads what it says from the model, so a new line from an agent changes
/// this view and leaves the list alone.
struct LiveRowLabel: View {
    let model: RepositoryModel
    /// The worktree's folder.
    let worktree: String
    /// The repository's folder name, which picks the working mark's daily
    /// animation (decision 171).
    let animationName: String

    private static let fontSize: CGFloat = 13
    private static let font = NSFont.systemFont(ofSize: fontSize)
    /// The room for how long, which every row keeps, so that the words before
    /// it end in line.
    private static let timeWidth: CGFloat = 44
    /// The room after the line, as much as the row leaves before it.
    private static let lineGap: CGFloat = 10
    /// The room the words keep before how long gives way.
    private static let wordsWidth: CGFloat = 130

    var body: some View {
        if let worktree = model.liveWorktree(worktree), let agent = worktree.agent, let row = worktree.historyWords {
            let leads = model.agentLeads(in: worktree)
            TimelineView(agent.minutes) { context in
                // How long goes first when there's little room, since what the
                // agent says matters more.
                ViewThatFits(in: .horizontal) {
                    line(row, agent, leads: leads, now: context.date, showsTime: true)
                    line(row, agent, leads: leads, now: context.date, showsTime: false)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
            // In the list's selected row SwiftUI takes the row for one filled
            // with the accent color, and turns gray words white. History's
            // selection is a light gray.
            .environment(\.backgroundProminence, .standard)
        }
    }

    private func line(_ row: LiveRowWords, _ agent: AgentLine, leads: Bool, now: Date, showsTime: Bool) -> some View {
        HStack(spacing: 7) {
            if !leads {
                WordsLine()
                    .padding(.trailing, Self.lineGap - 7)
            }
            if let mark = row.mark {
                AgentLineMark(mark: mark, animation: HouseWindowAnimation.forRepository(animationName, on: now))
            }
            FadingText(row.words)
                .foregroundStyle(tone(row))
                .overlay {
                    if row.state == .working {
                        TextShimmer(text: row.words, font: Self.font)
                    }
                }
                .frame(idealWidth: showsTime ? Self.wordsWidth : nil, maxWidth: .infinity, alignment: .leading)
            if showsTime {
                Text(agent.agents.first.flatMap { AgentLine.time(of: $0, now: now) } ?? "")
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: Self.timeWidth, alignment: .trailing)
            }
        }
        .font(.system(size: Self.fontSize))
        .lineLimit(1)
    }

    /// Amber while the agent waits for you, red when its turn ended with an
    /// error, and gray otherwise, since what it says isn't a commit's subject.
    private func tone(_ row: LiveRowWords) -> AnyShapeStyle {
        if case .waiting = row.state { return AnyShapeStyle(AgentColors.warn) }
        if row.mark == .failed { return AnyShapeStyle(Palette.red) }
        return AnyShapeStyle(.secondary)
    }
}

/// Holds a row's label in the list, which gets its clicks and speaks for it.
final class LiveRowLabelView: NSHostingView<LiveRowLabel> {
    required init(rootView: LiveRowLabel) {
        super.init(rootView: rootView)
        // The row says how big it is.
        sizingOptions = []
        safeAreaRegions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("Labels are made in code.")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }
}

extension EnvironmentValues {
    /// What right-clicking a worktree's row in history does with the worktree,
    /// by its folder, which the window knows (decision 176).
    @Entry var worktreeRowMenu: (String) -> [RefMenu.Entry] = { _ in [] }
}

/// The thin line between two things a row says, as between how much is
/// uncommitted and what an agent is doing in history's row, or between the
/// count of files and how many are staged over them. It's the text's color,
/// faint, since the separators' gray would hardly show on a selected row.
struct WordsLine: View {
    var body: some View {
        Rectangle()
            .fill(Color.primary.opacity(0.18))
            .frame(width: 1, height: 14)
            .accessibilityHidden(true)
    }
}
