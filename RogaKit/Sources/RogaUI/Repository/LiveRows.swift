import AgentHooks
import CommitGraph
import Foundation
import GitCore
import HistoryUI
import RepositoryEngine

/// What the rows at the top of history know about one of the repository's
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

    /// How much it needs someone, the most first, which decides the rows that
    /// stay when there are too many: an agent that waits, then conflicts, then
    /// an agent at work, then one that finished and left files or an error, then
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

/// A row that comes before the first commit in history.
enum TopRow: Equatable {
    /// A worktree with something going on, by its folder.
    case worktree(String)
    /// What stands for the worktrees that don't fit, and how many those are.
    case more(Int)
    /// What folds the rows up again once all of them show.
    case fewer

    /// The worktree's folder.
    var worktree: String? {
        if case .worktree(let path) = self { path } else { nil }
    }

    /// Which rows show, from the worktrees that have one, in the order git
    /// lists them, which no click changes.
    ///
    /// With more than `limit` of them, the last row says how many more there
    /// are. The ones someone has opened stay, so that a click never folds a
    /// row, and so do the ones where an agent waits, however many that is.
    /// What room is left goes to the ones that need someone most.
    static func rows(for worktrees: [LiveWorktree], keeping kept: Set<String>, limit: Int, showsAll: Bool) -> [TopRow] {
        guard worktrees.count > limit else { return worktrees.map { .worktree($0.path) } }
        if showsAll { return worktrees.map { .worktree($0.path) } + [.fewer] }
        func stays(_ worktree: LiveWorktree) -> Bool { kept.contains(worktree.path) || worktree.isWaiting }
        let byNeed = worktrees.enumerated().sorted { first, second in
            let (a, b) = (stays(first.element), stays(second.element))
            if a != b { return a }
            return (first.element.urgency, first.offset) < (second.element.urgency, second.offset)
        }
        let room = max(limit - 1, worktrees.count(where: stays))
        let shown = Set(byNeed.prefix(room).map(\.element.path))
        guard shown.count < worktrees.count else { return worktrees.map { .worktree($0.path) } }
        return worktrees.filter { shown.contains($0.path) }.map { .worktree($0.path) } + [.more(worktrees.count - shown.count)]
    }
}

// MARK: The rows before the first commit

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
        updateTopRows(redrawing: changed)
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

    /// What's known about a worktree that has a row. This one's can be there
    /// before the window has said anything about the worktrees.
    private func liveWorktreeOrOwn(_ path: String) -> LiveWorktree {
        liveWorktree(path) ?? withOwnState(LiveWorktree(facts: WorktreeFacts(worktree: Worktree(path: path))))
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
        return worktrees.filter { $0.isLive || $0.path == worktree && (hasWorkingTreeRow || holdsOwnRow) }
    }

    /// Works out the rows before the first commit and their lines, and keeps
    /// the selection on what it was on.
    ///
    /// - Parameter redrawing: Whether the list has to show its rows again even
    ///   when they're the same ones.
    func updateTopRows(redrawing: Bool = false) {
        // An agent here may commit the files someone is looking at and finish.
        // The row stays for as long as they do.
        if selectedChanges.isSelected, !hasWorkingTreeRow, liveWorktree(worktree)?.agent != nil { holdsOwnRow = true }
        let rows: [TopRow]
        if fileScope != nil {
            // A file's history is this worktree's.
            rows = showsWorkingTreeRow ? [.worktree(worktree)] : []
        } else {
            rows = TopRow.rows(for: worktreesWithRows, keeping: openedWorktrees.union([worktree]), limit: topRowLimit, showsAll: showsAllTopRows)
        }
        guard rows != topRows else {
            if redrawing { redrawTopRows() }
            return
        }
        let offset = rowOffset
        topRows = rows
        redrawTopRows()
        if selectedChanges.isSelected {
            if let row = workingTreeRow {
                moveSelection(to: [row])
            } else {
                selectRow(nil)
            }
        } else if !selectedRows.isEmpty, rowOffset != offset {
            moveSelection(to: IndexSet(selectedRows.map { $0 + rowOffset - offset }))
        }
    }

    /// Draws the rows' lines again, for a history that has changed or for
    /// other rows.
    func redrawTopRows() {
        let worktrees = topRows.compactMap(\.worktree)
        topLines = history.map { history in
            WorkingTreeLines(
                layout: history.lanes,
                heads: worktrees.map { path in headPosition(of: path, in: history) },
                dashed: Set(worktrees.indices.filter { !liveWorktreeOrOwn(worktrees[$0]).hasNoChanges }),
                plainRows: topRows.count { $0.worktree == nil }
            )
        } ?? WorkingTreeLines()
        historyRowsChanged()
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
        topRows.firstIndex(of: .worktree(worktree))
    }

    /// The folder of the other worktree a row stands for, if it does, and the
    /// window can show it.
    func otherWorktree(atRow row: Int) -> String? {
        guard topRows.indices.contains(row), let path = topRows[row].worktree, path != worktree,
              liveWorktree(path)?.canShow != false else { return nil }
        return path
    }

    /// Whether a row is the one that shows every worktree, or folds them up.
    func isFoldRow(_ row: Int) -> Bool {
        topRows.indices.contains(row) && topRows[row].worktree == nil
    }

    /// Shows every worktree that has something going on, or folds them up.
    func toggleTopRows() {
        showsAllTopRows.toggle()
        if !showsAllTopRows { openedWorktrees = [] }
        updateTopRows()
    }

    // MARK: What a row shows

    /// What the row of a worktree, or the one that stands for the rest, shows.
    func topRowContent(_ row: Int) -> CommitRowContent {
        let lanes = fileScope == nil ? (topLines.topRows.indices.contains(row) ? topLines.topRows[row] : nil) : fileWorkingTreeLanes
        guard let path = topRows[row].worktree else { return foldRowContent(topRows[row], lanes: lanes) }
        let isOwn = path == worktree
        let shown = liveWorktreeOrOwn(path)
        var content = if let workspace = jjWorkspace(at: path) {
            workingCopyContent(workspace, of: shown, isOwn: isOwn)
        } else {
            uncommittedContent(shown)
        }
        content.lanes = lanes
        content.isWorkingTree = true
        content.hasNoChanges = shown.hasNoChanges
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

    /// What an agent says in a worktree's row, which the row shows after how
    /// many files are uncommitted, if any are, or nil when it has none to show.
    func agentWords(atRow row: Int) -> LiveRowWords? {
        guard fileScope == nil, topRows.indices.contains(row), let path = topRows[row].worktree else { return nil }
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

    /// The row that stands for the worktrees that don't fit, or that folds
    /// them up again.
    private func foldRowContent(_ row: TopRow, lanes: LaneLayout.Row?) -> CommitRowContent {
        var content = CommitRowContent(shortID: "", subject: Self.foldTitle(row, isJJ: isJJWorkspace), lanes: lanes)
        content.isWorkingTree = true
        content.fold = row == .fewer ? .open : .folded
        return content
    }

    static func foldTitle(_ row: TopRow, isJJ: Bool) -> String {
        let (one, many) = isJJ ? ("workspace", "workspaces") : ("worktree", "worktrees")
        return switch row {
        case .more(let count): "\(count.formatted()) more \(count == 1 ? one : many)"
        default: "Show fewer \(many)"
        }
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

    /// Whether nothing in the worktree is uncommitted, so that its row's dot is
    /// the smaller, filled one and its line isn't dashed. A jj workspace's
    /// working copy is a change even with no files in it.
    var hasNoChanges: Bool {
        facts.uncommittedFiles == 0 && facts.statusFailure == nil && facts.worktree.jjWorkspace == nil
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
