import CommitGraph
import GitCore
import HistoryUI
import IconUI
import SwiftUI

/// The strip over the pane beside history (decision 189), which says what's
/// waiting or what just happened in the worktree, one thing at a time (`Shown`).
/// It shows only while there's something to say, and it stays put as the files
/// under it scroll.
///
/// With another commit selected it has the uncommitted changes: how many files
/// there are and how the message begins. A click goes back to them.
struct PaneStatus: View {
    let model: RepositoryModel
    let worktree: Worktree
    let monitor: AgentMonitor
    let list: RepositoryList
    /// The repository's folder name, which picks the daily animation of an
    /// agent's mark (decision 171).
    let folderName: String
    /// Whether it speaks of agents, as the sidebar does.
    var marks = AgentMarksSetting()
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private static let height: CGFloat = 36
    /// Where its words start, in line with the checks under it.
    private static let leading: CGFloat = 12

    /// What the strip says.
    enum Shown: Equatable {
        /// What Roga is doing or just did, with Undo, or what the worktree is
        /// stuck partway through.
        case activity
        /// A checkout that's taking a while.
        case checkout
        /// An agent that waits for you.
        case agent
        /// The uncommitted changes, while something else is selected.
        case waiting

        /// The most pressing one, or nil for no strip.
        static func first(hasActivity: Bool, isCheckingOut: Bool, agentWaits: Bool, changesWait: Bool) -> Shown? {
            if hasActivity { return .activity }
            if isCheckingOut { return .checkout }
            if agentWaits { return .agent }
            return changesWait ? .waiting : nil
        }
    }

    var body: some View {
        BranchActivity(branch: model.branch, switchBranch: model.openRefs) { words, _, speaks in
            let line = BranchBar.agentLine(worktree: worktree, monitor: monitor, marks: marks, list: list)
            let shown = worktree.isBare ? nil : Shown.first(
                hasActivity: speaks || BranchWords.isStuck(model.branch),
                isCheckingOut: model.phase.isReady && model.slowCheckout != nil,
                agentWaits: line?.isWaiting == true,
                changesWait: !model.showsMessageBox && model.hasChangesWaiting
            )
            VStack(spacing: 0) {
                if let shown {
                    strip(shown, words: words, line: line)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity)
            .clipped()
            .animation(reducesMotion ? nil : .snappy(duration: 0.24), value: shown)
        }
    }

    private func strip(_ shown: Shown, words: BranchWords, line: AgentLine?) -> some View {
        Group {
            switch shown {
            case .activity:
                alone(words)
                    .fixedSize()
                    .padding(.leading, Self.leading - 5)
            case .checkout:
                CheckoutNote(model: model)
                    .padding(.leading, Self.leading)
            case .agent:
                if let line {
                    BranchAgentLine(line: line, monitor: monitor, model: model, repositoryName: folderName)
                        .padding(.horizontal, Self.leading - BranchBar.partPadding)
                }
            case .waiting:
                WaitingChanges(model: model, leading: Self.leading)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Self.height)
        .background(Palette.titleRow)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Palette.separator)
                .frame(height: 1)
        }
        .accessibilityElement(children: .contain)
    }

    /// Roga's words without the line that comes before them after the branch.
    private func alone(_ words: BranchWords) -> BranchWords {
        var words = words
        words.startsWithLine = false
        return words
    }
}

/// The strip's words about the uncommitted changes while another commit is
/// selected: how many files, with their row's hollow dot in history, and how
/// the message begins. A click goes back to them, with the keyboard in the
/// message.
private struct WaitingChanges: View {
    let model: RepositoryModel
    let leading: CGFloat
    @State private var isHovering = false

    var body: some View {
        let draft = model.composer.shownMessage.prefix { !$0.isNewline }
        let hasFailed = model.statusFailure != nil
        let title = hasFailed ? RepositoryModel.statusFailureTitle : RepositoryModel.filesTitle(model.uncommittedFiles)
        Button(action: model.writeMessage) {
            HStack(spacing: 8) {
                Circle()
                    .strokeBorder(dotColor, lineWidth: 2)
                    .frame(width: 9, height: 9)
                    .accessibilityHidden(true)
                Text(title)
                    .fontWeight(.medium)
                    .foregroundStyle(hasFailed ? Palette.red : .primary)
                    .fixedSize()
                if !draft.isEmpty {
                    Text(draft)
                        .foregroundStyle(.secondary)
                        .truncationMode(.tail)
                }
                Spacer(minLength: 0)
                Icon.chevronDown.image
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .font(.system(size: 12.5))
            .monospacedDigit()
            .padding(.horizontal, leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(isHovering ? Palette.hover : .clear)
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
        }
        .buttonStyle(.plain)
        .help(model.isJJWorkspace ? "Show Working Copy" : "Show Changes")
        .accessibilityLabel(title)
        .accessibilityValue(String(draft))
    }

    /// The color of the uncommitted row's dot, or gray in a file's history
    /// that leaves the row out.
    private var dotColor: Color {
        guard let row = model.workingTreeRow, let color = model.rowContent(row).lanes?.color else { return .secondary }
        return Palette.lane(color)
    }
}
