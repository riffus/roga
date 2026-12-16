import AppKit
import GitCore
import HistoryUI
import MenuUI
import SwiftUI

/// Places the AppKit commit list in SwiftUI (decision 7). The list reads
/// rows from the model itself, and SwiftUI only tells it when history or the
/// selected row has changed.
struct CommitList: NSViewRepresentable {
    let model: RepositoryModel
    /// The model's history version, so that SwiftUI updates the list when it
    /// changes.
    let version: Int
    /// The model's selected rows, which are set from outside the list when a
    /// new history puts the commit in another row, or when the commit panel
    /// goes to a parent, or when a branch is reviewed.
    let selectedRows: IndexSet
    /// Shows one of the repository's worktrees in the window, by its folder,
    /// with a commit selected in it.
    let showWorktree: (String, ObjectID?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model)
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.controller.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.showWorktree = showWorktree
        context.coordinator.worktreeMenu = context.environment.worktreeRowMenu
        context.coordinator.agentAnimationName = context.environment[ListedRepository.self]?.folderName ?? ""
        context.coordinator.follow(model)
        context.coordinator.show(version, selecting: selectedRows)
    }

    final class Coordinator {
        let controller: CommitTableController
        var showWorktree: (String, ObjectID?) -> Void = { _, _ in }
        /// What right-clicking a worktree's row offers besides what the
        /// changes in it do.
        var worktreeMenu: (String) -> [RefMenu.Entry] = { _ in [] }
        /// The repository's folder name, which picks the daily animation of an
        /// agent's mark (decision 171).
        var agentAnimationName = ""
        private var shownVersion: Int?
        /// What agents say in the worktrees' rows, by the worktree's folder.
        /// Each one is kept while its worktree has a row, so that nothing in
        /// it starts over as the rows around it change.
        private var labels: [String: LiveRowLabelView] = [:]

        /// The model of the worktree the window shows, which changes as the
        /// window goes to another while the list stays (decision 176).
        private var model: RepositoryModel

        init(model: RepositoryModel) {
            self.model = model
            controller = CommitTableController(source: CommitTableController.Source(
                count: { 0 }, content: { _ in CommitRowContent(shortID: "") }, loadText: { _ in [] }, selectRows: { _ in }
            ))
            controller.source = source
            follow(model)
        }

        /// What the list shows, which is always the model's of the worktree on
        /// screen.
        private var source: CommitTableController.Source {
            var source = CommitTableController.Source(
                count: { [unowned self] in model.rowCount },
                content: { [unowned self] in model.rowContent($0) },
                loadText: { [weak self] in await self?.model.loadText(for: $0) ?? [] },
                selectRows: { [unowned self] in select($0) }
            )
            source.rowsBeforeCommits = { [unowned self] in model.rowOffset }
            source.label = { [unowned self] in label(atRow: $0) }
            source.toggleFold = { [unowned self] in model.toggleTopRows() }
            source.checkOut = { [unowned self] badge in model.checkOut(badge, showWorktree: showWorktree) }
            source.goToRow = { [unowned self] row in model.goToRow(row, showWorktree: showWorktree) }
            source.menuEntries = { [unowned self] row, badge in
                model.menuEntries(forRow: row, badge: badge, worktreeMenu: worktreeMenu, showWorktree: showWorktree)
            }
            source.pointAtRow = { [unowned self] in model.pointAt(row: $0) }
            source.resolveConflict = { [unowned self] in model.resolveConflict(atRow: $0) }
            source.cancel = { [unowned self] in model.leaveFileScope() }
            return source
        }

        /// Shows another worktree's history in the list, which has the same
        /// commits in the same rows, so nothing moves.
        func follow(_ model: RepositoryModel) {
            if model !== self.model {
                self.model.rowsInView = { 0..<0 }
                self.model.revealRow = { _ in }
                self.model = model
                shownVersion = nil
            }
            // The window builds a new list when it shows another repository,
            // and a list that's gone shows nothing.
            model.rowsInView = { [weak controller] in controller?.rowsInView ?? 0..<0 }
            model.revealRow = { [weak controller] in controller?.reveal(row: $0) }
        }

        /// A click on another worktree's row shows that worktree, whose row is
        /// in the same place (decision 176).
        private func select(_ rows: IndexSet) {
            if rows.count == 1, let row = rows.first, let worktree = model.otherWorktree(atRow: row) {
                showWorktree(worktree, nil)
            } else {
                model.selectRows(rows)
            }
        }

        func show(_ version: Int, selecting rows: IndexSet) {
            if version != shownVersion {
                shownVersion = version
                let worktrees = Set(model.topRows.compactMap(\.worktree))
                labels = labels.filter { worktrees.contains($0.key) }
                for (worktree, label) in labels { label.rootView = content(of: worktree) }
                controller.reloadData()
            }
            controller.select(rows: rows)
        }

        /// What an agent says in a worktree's row, or nil for a row that says
        /// something else.
        private func label(atRow row: Int) -> NSView? {
            guard model.agentWords(atRow: row) != nil, let worktree = model.topRows[row].worktree else { return nil }
            if let label = labels[worktree] { return label }
            let label = LiveRowLabelView(rootView: content(of: worktree))
            labels[worktree] = label
            return label
        }

        private func content(of worktree: String) -> LiveRowLabel {
            LiveRowLabel(model: model, worktree: worktree, animationName: agentAnimationName)
        }
    }
}
