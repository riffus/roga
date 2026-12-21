import AgentHooks
import CommitGraph
import Foundation
import GitCore
import HistoryUI
import RepositoryEngine

/// What history's rows for worktrees know about one of the repository's
/// worktrees (decision 176). The window hands the model one for every worktree
/// with files, in the order git lists them, whichever of them has a row.
struct LiveWorktree: Equatable {
    /// What the repository's other lists of worktrees say about it.
    var facts: WorktreeFacts
    /// How many of its uncommitted files have staged changes.
    var stagedFiles = 0
    /// What agents are doing there, as the branch's row says it. A finished
    /// one stays a moment after someone has looked (decision 100), so that the
    /// row someone clicks doesn't go as they click it.
    var agent: AgentLine?
    /// Where it is in the menu of worktrees, for the shortcut that shows it.
    var index: Int?

    var path: String { facts.worktree.path }

    /// Whether it has uncommitted files, or may have, since git can't list them.
    private var hasFiles: Bool {
        facts.uncommittedFiles > 0 || facts.statusFailure != nil
    }

    /// What history says about its agents. One that finished and left no
    /// uncommitted files has nothing there for anyone to look at, so history
    /// leaves it out, unless its turn ended with an error (decision 188).
    var historyAgent: AgentLine? {
        guard let agent, hasFiles || agent.agents.contains(where: { $0.phase != .finished(failed: false) }) else { return nil }
        return agent
    }

    /// Whether it has a row of its own: while it has uncommitted files or git
    /// can't list them, while history says something about an agent there, and
    /// always for a jj workspace, whose working copy is a change even before it
    /// changes a file, as `jj log` has it (decision 142).
    var isLive: Bool {
        hasFiles || historyAgent != nil || facts.worktree.jjWorkspace != nil
    }

    /// Whether the window can show it, which it can't while the worktree is
    /// being deleted.
    var canShow: Bool { !facts.isDeleting }

    /// Whether some of its files have conflicts, or a merge or a rebase
    /// stopped on them.
    var hasConflicts: Bool {
        facts.hasConflicts || facts.unfinished?.hasConflicts == true
    }

    /// Whether an agent there waits for an answer.
    var isWaiting: Bool {
        if case .waiting = agent?.summary.state { true } else { false }
    }

    /// How much it needs someone, the most first, which orders the worktrees
    /// in the refs card: an agent that waits, then conflicts, then an agent at
    /// work, then one that finished and left files or an error, then
    /// uncommitted files, then a worktree with nothing to look at.
    var urgency: Int {
        switch historyAgent?.summary.state {
        case .waiting: return 0
        case _ where hasConflicts: return 1
        case .working: return 2
        case .finished: return 3
        case nil: return hasFiles ? 4 : 5
        }
    }
}

/// What a list of worktrees says about the agents in one: a mark, and what the
/// agent is doing.
struct LiveRowWords: Equatable {
    var state: AgentSummary.State
    /// What starts the words, or nil for an agent that finished once someone
    /// has looked, since its blue dot means that nobody has.
    var mark: AgentLine.Mark?
    var words: String

    /// The words for a worktree, or nil with no agent there, or while it's
    /// being deleted.
    init?(_ worktree: LiveWorktree) {
        guard let agent = worktree.agent, !worktree.facts.isDeleting else { return nil }
        let row = agent.row()
        state = agent.summary.state
        mark = if agent.hasFailed {
            .failed
        } else if state == .finished, worktree.facts.agent == nil {
            nil
        } else {
            .agent(state)
        }
        let said = [row.lead.words, row.words ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        words = said.isEmpty ? row.lead.spoken : said
    }
}

extension LiveWorktree {
    /// What its row in history says about its agents, after how many files are
    /// uncommitted (decision 181). A jj change with conflicts has its mark and
    /// Resolve… there instead, unless an agent waits for someone.
    var historyWords: LiveRowWords? {
        guard historyAgent != nil else { return nil }
        if facts.worktree.jjWorkspace != nil, hasConflicts, !isWaiting { return nil }
        return LiveRowWords(self)
    }

    /// What its row in the refs card says, which has room for one thing:
    /// conflicts, or that git can't list its files, come before an agent that
    /// doesn't wait for anyone.
    var cardWords: LiveRowWords? {
        if hasConflicts || facts.statusFailure != nil, !isWaiting { return nil }
        return LiveRowWords(self)
    }
}

/// History's rows for worktrees: which worktrees have one, and where they are
/// among the commits (decision 202).
struct WorktreeRows: Equatable {
    /// The worktrees' folders, from the top row down.
    private(set) var folders: [String] = []
    /// The commit each row is right above, by its number in the commits
    /// history lists, or nil for a row at the top.
    private(set) var commits: [Int?] = []
    /// Where the rows are among the commits'.
    private(set) var places = InsertedRows()

    /// No rows for worktrees.
    init() {}

    /// Rows for worktrees in the order git lists them, each right above a
    /// commit or at the top. The ones at the top come first, and the ones
    /// above one commit keep git's order.
    init(_ worktrees: [(folder: String, commit: Int?)]) {
        let sorted = worktrees.enumerated().sorted { first, second in
            (first.element.commit ?? -1, first.offset) < (second.element.commit ?? -1, second.offset)
        }
        folders = sorted.map(\.element.folder)
        commits = sorted.map(\.element.commit)
        places = InsertedRows(above: commits)
    }

    /// How many rows there are for worktrees.
    var count: Int { folders.count }

    /// The folder of the worktree whose row a row is, or nil for a commit's.
    func folder(atRow row: Int) -> String? {
        places.index(ofRow: row).map { folders[$0] }
    }

    /// The row of a worktree, by its folder, if it has one.
    func row(of folder: String) -> Int? {
        folders.firstIndex(of: folder).map { places.rows[$0] }
    }

    /// The number of the commit in a row, among the commits history lists, or
    /// nil for a worktree's row.
    func commit(atRow row: Int) -> Int? {
        places.commit(atRow: row)
    }

    /// The row of a commit, by its number among the commits history lists.
    func row(ofCommit commit: Int) -> Int {
        places.row(ofCommit: commit)
    }

    /// How many commits come before a row.
    func commits(before row: Int) -> Int {
        places.commits(before: row)
    }

    /// The rows that some of `before`'s rows are in now: each worktree's own,
    /// while it still has one, and each commit's.
    func moving(_ rows: IndexSet, from before: WorktreeRows) -> IndexSet {
        IndexSet(rows.compactMap { row in
            places.moving(row, from: before.places) { self.row(of: before.folders[$0]) }
        })
    }
}

// MARK: The worktrees' rows

extension RepositoryModel {
    /// Takes what's going on in the repository's worktrees, from the window,
    /// whenever any of it changes.
    func show(liveWorktrees worktrees: [LiveWorktree]) {
        guard worktrees != liveWorktrees else { return }
        let before = liveWorktrees
        liveWorktrees = worktrees
        // Another commit or another badge changes what the rows draw, and what
        // an agent says only changes its row's own words.
        let changed = before.map(\.drawn) != worktrees.map(\.drawn)
        updateWorktreeRows(redrawing: changed)
    }

    /// Opens the refs card, from the branch's name, or from the title row in a
    /// bare repository, which has no branch checked out.
    func openRefs() {
        refs.openCard(at: isBare ? .titleRow : .branch)
    }

    /// What's known about a worktree, with what this model has read itself for
    /// its own, which is fresher than the sidebar's look.
    func liveWorktree(_ path: String) -> LiveWorktree? {
        guard let worktree = liveWorktrees.first(where: { $0.path == path }) else { return nil }
        return path == self.worktree ? withOwnState(worktree) : worktree
    }

    private func withOwnState(_ worktree: LiveWorktree) -> LiveWorktree {
        var worktree = worktree
        worktree.facts.uncommittedFiles = uncommittedFiles
        worktree.facts.statusFailure = statusFailure
        worktree.facts.unfinished = branch.unfinished
        worktree.facts.hasConflicts = branch.unfinished?.hasConflicts == true
        worktree.stagedFiles = stagedFiles
        return worktree
    }

    /// The worktrees that have a row, in the order git lists them. This one's
    /// is there as soon as this model knows it has uncommitted files, before
    /// the window has said anything about the worktrees.
    private var worktreesWithRows: [LiveWorktree] {
        var worktrees = liveWorktrees.map { $0.path == worktree ? withOwnState($0) : $0 }
        if !worktrees.contains(where: { $0.path == worktree }) {
            worktrees.insert(withOwnState(LiveWorktree(facts: WorktreeFacts(worktree: Worktree(path: worktree)))), at: 0)
        }
        return worktrees.filter { $0.isLive || $0.path == worktree && hasWorkingTreeRow }
    }

    /// Works out which worktrees have rows, where they go among the commits and
    /// their lines, and keeps the selection on what it was on. When this
    /// worktree's row goes while it's selected, the commit `HEAD` is on takes
    /// its place, and when the row comes back before anything else is
    /// selected, it's selected again (decision 193).
    ///
    /// - Parameter redrawing: Whether the list has to show its rows again even
    ///   when they're the same ones in the same places, as for a history that
    ///   has changed.
    func updateWorktreeRows(redrawing: Bool = false) {
        let folders = if fileScope != nil {
            // A file's history is this worktree's, and its row is at the top.
            showsWorkingTreeRow ? [worktree] : []
        } else {
            worktreesWithRows.map(\.path)
        }
        let before = worktreeRows
        let rows = WorktreeRows(folders.map { folder in (folder, commit(underRowOf: folder)) })
        guard rows != before || redrawing else { return }
        worktreeRows = rows
        worktreeLines = if fileScope == nil, let history {
            WorkingTreeLines(layout: history.lanes, above: rows.commits)
        } else {
            WorkingTreeLines()
        }
        historyRowsChanged()
        guard rows != before else { return }
        let comeOrGone = Set(rows.folders) != Set(before.folders)
        if selectedChanges.isSelected {
            if let row = workingTreeRow {
                moveSelection(to: [row])
            } else {
                selectInPlaceOfChanges()
            }
        } else if comeOrGone, let row = workingTreeRow, let commit = commitInPlaceOfChanges, selectedCommit.id == commit, selectedRows.count <= 1 {
            selectRow(row)
        } else if !selectedRows.isEmpty {
            moveSelection(to: rows.moving(selectedRows, from: before))
        }
    }

    /// The commit a worktree's row goes right above, by its number among the
    /// commits history lists, or nil while history doesn't have it.
    private func commit(underRowOf folder: String) -> Int? {
        guard fileScope == nil, let history else { return nil }
        return headPosition(of: folder, in: history).flatMap(history.lanes.row(of:))
    }

    /// The commit a worktree's line runs down to, by what history read along
    /// with its commits rather than what the window has read since, so that a
    /// line never leads to a commit history doesn't have yet.
    private func headPosition(of path: String, in history: History) -> CommitGraph.Position? {
        if path == worktree { return history.head }
        guard let worktree = liveWorktrees.first(where: { $0.path == path })?.facts.worktree else { return nil }
        let known = history.refs.detachedHeads[path]
            ?? worktree.branch.flatMap { branch in history.refs.refs.first { $0.name == branch }?.peeled }
            ?? worktree.head
        return known.flatMap { history.graph.position(of: $0) }
    }

    /// The row of this worktree's uncommitted changes, while it has one.
    var workingTreeRow: Int? {
        worktreeRows.row(of: worktree)
    }

    /// The folder of the other worktree a row stands for, if it does, and the
    /// window can show it.
    func otherWorktree(atRow row: Int) -> String? {
        guard let path = worktreeRows.folder(atRow: row), path != worktree,
              liveWorktree(path)?.canShow != false else { return nil }
        return path
    }

    // MARK: What a row shows

    /// What a worktree's row shows.
    func worktreeRowContent(_ row: Int, of path: String) -> CommitRowContent {
        let lanes = fileScope == nil ? worktreeLanes(atRow: row) : fileWorkingTreeLanes
        let isOwn = path == worktree
        let shown = liveWorktree(path) ?? withOwnState(LiveWorktree(facts: WorktreeFacts(worktree: Worktree(path: path))))
        var content = if let workspace = jjWorkspace(at: path) {
            workingCopyContent(workspace, of: shown, isOwn: isOwn)
        } else {
            uncommittedContent(shown)
        }
        content.lanes = lanes
        content.isWorkingTree = true
        // A jj workspace's working copy is a change even with no files in it,
        // so its dot stays hollow.
        content.hasNoChanges = shown.facts.uncommittedFiles == 0 && shown.facts.statusFailure == nil && shown.facts.worktree.jjWorkspace == nil
        content.isLit = isOwn && isUncommittedRowLit
        if shown.facts.isDeleting {
            content.subject = "Deleting…"
            content.body = nil
            content.isWarning = false
        }
        if fileScope == nil { content.help = WorktreeMenu.help(for: shown.facts, index: shown.index) }
        if isOwn { content.stackLine = stackLine(atRow: row) }
        if namesWorktrees {
            // A jj workspace's badge is its name, which no commit has. A git
            // worktree's branch has its badge on the commit the row's line runs
            // to (decision 181), so only VoiceOver says it here.
            if let workspace = shown.facts.worktree.jjWorkspace {
                if content.badges.isEmpty { content.badges = [CommitRowContent.Badge(title: workspace + "@", kind: isOwn ? .currentWorkspace : .workspace)] }
            } else {
                content.spokenName = shown.facts.worktree.title
            }
        }
        if fileScope == nil, shown.historyWords != nil, let agent = shown.agent {
            // The row's label draws what the agent says, and this is for
            // VoiceOver.
            content.body = [content.body, agent.help(now: .now)].compactMap(\.self).joined(separator: ", ")
        }
        return content
    }

    /// The graph in a worktree's row: its dot and line, and the commits' lines
    /// that cross it on the way to the commit below.
    private func worktreeLanes(atRow row: Int) -> LaneLayout.Row? {
        guard let index = worktreeRows.places.index(ofRow: row), worktreeLines.rows.indices.contains(index) else { return nil }
        var lanes = worktreeLines.rows[index]
        if let commit = worktreeRows.commits[index], let history, commit < history.lanes.count {
            lanes.lines = WorkingTreeLines.crossing(above: markedLanes(atRow: commit, in: history)) + lanes.lines
        }
        return lanes
    }

    /// What an agent says in a worktree's row, which the row shows after how
    /// many files are uncommitted, if any are, or nil when it has none to show.
    func agentWords(atRow row: Int) -> LiveRowWords? {
        guard fileScope == nil, let path = worktreeRows.folder(atRow: row) else { return nil }
        return liveWorktree(path)?.historyWords
    }

    /// Whether what an agent says is all a worktree's row says, besides a jj
    /// workspace's badge: while nothing there is uncommitted, which the row's
    /// smaller dot says already (decision 188).
    func agentLeads(in worktree: LiveWorktree) -> Bool {
        let facts = worktree.facts
        guard worktree.historyWords != nil, facts.uncommittedFiles == 0, facts.statusFailure == nil else { return false }
        guard facts.worktree.jjWorkspace != nil else { return facts.unfinished == nil }
        return !facts.isStale && (worktree.path != self.worktree || resolvingChange == nil)
    }

    /// Whether the rows say whose they are, which takes more than one worktree.
    private var namesWorktrees: Bool { liveWorktrees.count > 1 && fileScope == nil }

    /// What a git worktree's row says about its uncommitted files.
    private func uncommittedContent(_ worktree: LiveWorktree) -> CommitRowContent {
        let unfinished = worktree.facts.unfinished
        if worktree.facts.statusFailure != nil {
            // In red, since nobody can tell what's uncommitted until it's
            // fixed. The panel has git's message.
            return CommitRowContent(
                shortID: "",
                subject: [unfinished?.verb, Self.statusFailureTitle].compactMap(\.self).joined(separator: " · "),
                isWarning: true
            )
        }
        if agentLeads(in: worktree) { return CommitRowContent(shortID: "") }
        let isWarning = unfinished?.hasConflicts == true
        // What's underway and what the agent does say enough with no files.
        let saysFiles = worktree.facts.uncommittedFiles > 0 || worktree.historyWords == nil || unfinished?.verb == nil
        let files = saysFiles ? Self.filesTitle(worktree.facts.uncommittedFiles) : nil
        return CommitRowContent(
            shortID: "",
            subject: isWarning ? unfinished?.title : [unfinished?.verb, files].compactMap(\.self).joined(separator: " · "),
            body: isWarning ? files.map { "· \($0)" } : nil,
            isWarning: isWarning
        )
    }

    /// The jj workspace at a folder, as history read it, when the folder is
    /// one.
    private func jjWorkspace(at path: String) -> JJWorkspace?? {
        if path == worktree { return isJJWorkspace ? .some(history?.jj?.workspace(at: path)) : nil }
        guard liveWorktrees.first(where: { $0.path == path })?.facts.worktree.jjWorkspace != nil else { return nil }
        return .some(history?.jj?.workspace(at: path))
    }

    /// What a jj workspace's row says about its working copy, which is a
    /// change, with a description once someone writes one (decision 141).
    private func workingCopyContent(_ workspace: JJWorkspace?, of worktree: LiveWorktree, isOwn: Bool) -> CommitRowContent {
        if worktree.facts.statusFailure != nil { return uncommittedContent(worktree) }
        var files = switch worktree.facts.uncommittedFiles {
        case 0: "no changes"
        case 1: "1 changed file"
        default: "\(worktree.facts.uncommittedFiles.formatted()) changed files"
        }
        // jj won't run in a workspace that another one left stale until its
        // files are updated (decision 142).
        if worktree.facts.isStale { files = "working copy stale, " + files }
        // A fix for a conflict says which (decision 145).
        let resolving = isOwn ? resolvingChange.map { "Resolving \($0.letters)" } : nil
        let description = workspace?.subject ?? ""
        let badges = workspace.map { [CommitRowContent.Badge(title: $0.name + "@", kind: isOwn ? .currentWorkspace : .workspace)] } ?? []
        let filesFirst = files.prefix(1).uppercased() + files.dropFirst()
        // What an agent says follows the files, or the badge with none, as in
        // a git worktree's row, and takes the description's room and the
        // conflict's.
        if fileScope == nil, worktree.historyWords != nil {
            let subject = agentLeads(in: worktree) ? nil : resolving ?? filesFirst
            return CommitRowContent(shortID: "", badges: badges, subject: subject, body: description.isEmpty ? nil : description)
        }
        let subject = resolving ?? description
        return CommitRowContent(
            shortID: "",
            badges: badges,
            subject: subject.isEmpty ? filesFirst : subject,
            body: subject.isEmpty ? nil : "· \(files)",
            conflict: isOwn ? workingCopyConflict : workspace.flatMap { otherWorkingCopyConflict($0) }
        )
    }
}

private extension LiveWorktree {
    /// What its row draws itself.
    struct Drawn: Equatable {
        var worktree: LiveWorktree
        /// Whether a view after that shows what an agent says, which changes
        /// without the row.
        var hasWords: Bool
    }

    var drawn: Drawn {
        var drawn = self
        drawn.agent = nil
        drawn.facts.agent = nil
        drawn.facts.upstream = nil
        drawn.facts.aheadOfMain = nil
        drawn.stagedFiles = 0
        return Drawn(worktree: drawn, hasWords: historyWords != nil)
    }
}
