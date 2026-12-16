import GitCore
import SwiftUI

/// The branch in the row along the top of the window, after the repository's
/// name, while the pane is beside history (decision 189): the branch, which
/// opens the refs card, the counts that push and pull, and Fetch. In a narrower
/// window, `BranchBar` has them in a row of their own.
struct TitleRowBranch: View {
    let model: RepositoryModel
    let worktree: Worktree
    /// The repository's name, for what the refs card says about the checkout.
    let repositoryName: String
    /// The repository's folder name, which picks the daily animation of an
    /// agent's mark (decision 171).
    let folderName: String
    /// What's done with the repository's worktrees, from the refs card.
    let actions: WorktreeActions
    /// Shows one of the repository's worktrees in the window.
    let showWorktree: (String, ObjectID?) -> Void

    var body: some View {
        if worktree.isBare {
            Text(worktree.title)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.horizontal, BranchBar.partPadding)
        } else {
            BranchActivity(branch: model.branch, switchBranch: model.openRefs) { _, counts, _ in
                HStack(spacing: 2) {
                    BranchControl(
                        model: model, worktree: worktree, repositoryName: repositoryName, folderName: folderName,
                        actions: actions, showWorktree: showWorktree, isInTitleRow: true
                    )
                    .background {
                        Color.clear.modifier(NewRefPopovers(branch: model.branch, worktree: worktree, showWorktree: showWorktree, opensOnPress: false))
                    }
                    next(counts)
                        .fixedSize()
                        .layoutPriority(2)
                    BranchButtons(branch: model.branch, worktree: worktree, showWorktree: showWorktree, showOperationLog: model.showOperationLog, showsNewBranch: false)
                        .layoutPriority(2)
                }
                .lineLimit(1)
            }
        }
    }

    /// Pushing or pulling is what's next only once there's nothing to commit.
    private func next(_ counts: BranchCounts) -> BranchCounts {
        var counts = counts
        counts.isNext = !model.showsMessageBox && !model.hasChangesWaiting
        return counts
    }
}
