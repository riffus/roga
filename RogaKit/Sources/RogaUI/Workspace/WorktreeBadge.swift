import GitCore
import IconUI
import SwiftUI

/// The one number about a worktree, at the end of its row in history.
enum WorktreeBadge: Equatable {
    /// Uncommitted files, some with conflicts, in red.
    case conflicts(Int)
    /// git couldn't list the uncommitted files, which an orange triangle says.
    case cantList
    /// Uncommitted files, in orange as in the sidebar.
    case uncommitted(Int)
    /// Commits to pull, in gray, because clicking the row doesn't pull.
    case behind(Int)
    /// Commits to push, in gray, because clicking the row doesn't push. For a
    /// branch that has never had an upstream, it's the commits that the
    /// main branch doesn't have, which haven't gone anywhere yet.
    case ahead(Int)

    /// The most pressing of what a worktree has waiting: conflicts, then files
    /// git couldn't list, then uncommitted files, then commits to pull, then
    /// commits to push. A branch that has never had an upstream counts what it
    /// would push against the main branch, as the refs card does, so that a
    /// worktree whose commits haven't gone anywhere doesn't look like one with
    /// nothing waiting. Only one shows, and the rest is in the tooltip.
    init?(for facts: WorktreeFacts) {
        if facts.hasConflicts, facts.uncommittedFiles > 0 {
            self = .conflicts(facts.uncommittedFiles)
        } else if facts.statusFailure != nil {
            self = .cantList
        } else if facts.uncommittedFiles > 0 {
            self = .uncommitted(facts.uncommittedFiles)
        } else if let upstream = facts.upstream {
            guard !upstream.isGone else { return nil }
            if upstream.behind > 0 {
                self = .behind(upstream.behind)
            } else if upstream.ahead > 0 {
                self = .ahead(upstream.ahead)
            } else {
                return nil
            }
        } else if let main = facts.aheadOfMain, main.ahead > 0 {
            self = .ahead(main.ahead)
        } else {
            return nil
        }
    }
}

struct WorktreeBadgeView: View {
    let badge: WorktreeBadge

    var body: some View {
        HStack(spacing: 2) {
            switch badge {
            case .conflicts(let count), .uncommitted(let count):
                Text(count, format: .number)
            case .cantList:
                Icon.warning.image
            case .behind(let count):
                Text("↓" + count.formatted())
            case .ahead(let count):
                Text("↑" + count.formatted())
            }
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .foregroundStyle(color)
        .lineLimit(1)
        .padding(.trailing, 4)
        .accessibilityHidden(true)
    }

    private var color: AnyShapeStyle {
        switch badge {
        case .conflicts: AnyShapeStyle(Palette.red)
        case .cantList, .uncommitted: AnyShapeStyle(Color.orange)
        case .behind, .ahead: AnyShapeStyle(.secondary)
        }
    }
}
