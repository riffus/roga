import AgentEngine
import AppKit
import DiffUI
import GitCore
import IconUI
import MenuUI
import RepositoryEngine
import SwiftUI

/// A file's row in one scroll of files (decision 189), with its diff under it
/// while it's open: the check that stages it, what changed and how much, and what
/// can be done with it. It stays at the top of the pane while its diff goes by.
struct StackedFileRow: View {
    /// The row in its AppKit view, which shows one file after another.
    struct Hosted: View {
        let key: StackedFiles.Key?
        let files: StackedFiles

        var body: some View {
            if let key, let row = files.row(key) {
                StackedFileRow(row: row, files: files)
                    .environment(\.self, files.environment)
            }
        }
    }

    let row: StackedFiles.Row
    let files: StackedFiles
    @State private var isHovering = false
    @State private var menuOpener = RefMenuOpener()
    /// What a file's menu has anywhere: its history, its blame and where it is.
    @Environment(\.fileMenu) private var fileMenu
    /// The agents, for asking the one Describe runs to resolve conflicts. A view
    /// that's tested on its own has none.
    @Environment(AgentProvider.self) private var agents: AgentProvider?

    /// How far what's staged of a partly staged file is from the edge, which puts
    /// its check under the file's name.
    private static let stagedIndent = 34.0

    private var changes: SelectedChanges { files.changes }
    private var file: DiffFile { row.file }
    private var isUncommitted: Bool { if case .changes = files.subject { true } else { false } }
    private var isOpen: Bool { files.isOpen(row) }
    private var conflicts: ConflictSummary? { row.group == .conflicted ? files.reader(row.key)?.shown?.conflicts : nil }
    private var agentWork: SelectedChanges.AgentWork? {
        isUncommitted && row.group == .conflicted ? changes.agentWork[file.path] : nil
    }

    var body: some View {
        VStack(spacing: 0) {
            line
                .frame(height: StackedFiles.rowHeight)
            agentNote
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(files.hasKeyboard && files.selectedKey == row.key ? Palette.selectedBand : Palette.band)
        .overlay(alignment: .top) { hairline }
        .overlay(alignment: .bottom) {
            if isOpen || files.rows.last?.key == row.key { hairline }
        }
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
    }

    private var hairline: some View {
        Rectangle()
            .fill(Palette.separator)
            .frame(height: 1)
    }

    private var line: some View {
        HStack(spacing: 8) {
            if row.isStagedPart {
                Color.clear.frame(width: Self.stagedIndent - 16)
            }
            if let check = row.check {
                FileCheckBox(check: check, title: checkTitle, label: "\(checkTitle) \(file.path)") { files.toggleCheck(row.key) }
            }
            title
            Spacer(minLength: 0)
            trailing
        }
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            files.select(row.key, takesKeyboard: true)
            files.toggleOpen(row.key)
        }
        .overlay {
            RefMenuArea(entries: [], entriesOnOpen: { entries })
        }
    }

    /// What the file is, which folds it and opens it.
    private var title: some View {
        HStack(spacing: 8) {
            Chevron(pointsDown: isOpen)
                .frame(width: 10)
            if row.isStagedPart {
                Text("Staged")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
            } else {
                Text(file.status.letter)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(file.status.color)
                    .frame(width: 10)
                if file.isSubmodule {
                    Icon.submodule.image
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Text(file.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)
                let location = file.location()
                if !location.isEmpty {
                    Text(location)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if let note {
                    // The name needs the room more.
                    ViewThatFits(in: .horizontal) {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                        Color.clear.frame(width: 0, height: 0)
                    }
                }
            }
        }
        .help(file.changeDescription)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.isStagedPart ? "Staged in \(file.path)" : file.changeDescription)
        .accessibilityValue(isOpen ? "Expanded" : "Collapsed")
        .accessibilityAddTraits(files.selectedKey == row.key ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { files.toggleOpen(row.key) }
    }

    /// Which list of a stash the file is in, and why it's folded when nobody
    /// folded it.
    private var note: String? {
        if !isUncommitted, files.rows.count > 1, case .group(let group) = row.key.part, let group {
            return files.isJJWorkspace ? group.jjTitle : group.title
        }
        guard !isOpen, row.check != .on, file.status != .deleted, file.changedLines > StackedFiles.longest else { return nil }
        return "\(file.changedLines.formatted()) lines"
    }

    private var checkTitle: String {
        switch row.check {
        case .on: "Unstage File"
        case .unavailable: row.group == .conflicted ? "Resolve the conflicts to stage this file" : "Stage or update the submodule with the buttons on its row"
        case .off, .partly, nil: "Stage File"
        }
    }

    // MARK: The end of the row

    @ViewBuilder private var trailing: some View {
        HStack(spacing: 4) {
            if isHovering, !row.isStagedPart { hoverButtons }
            if row.group == .conflicted {
                conflictButtons
            } else if file.isSubmodule, let buttons = submoduleButtons {
                buttons
            }
            FileCounts(file: file, hidesZero: true)
                .fixedSize()
                .padding(.horizontal, 4)
            if !row.isStagedPart { moreButton }
        }
        .layoutPriority(1)
    }

    /// Throwing the file's changes away, in red, and in a jj workspace squashing
    /// them into the parent.
    @ViewBuilder private var hoverButtons: some View {
        if isUncommitted, let group = row.group {
            if files.isJJWorkspace {
                if SelectedChanges.jjCanEdit(file, in: group) {
                    Button("Discard File") {
                        guard NSApp.currentEvent?.isRepeatedClick != true else { return }
                        changes.jjDiscard(file, in: group)
                    }
                    .buttonStyle(.diffHeader(isDestructive: true))
                    .fixedSize()
                    Button("Squash into Parent") { changes.jjSquash(file, in: group) }
                        .buttonStyle(.diffHeader())
                        .fixedSize()
                }
            } else if let way = group.discarding(file) {
                Button(way.fileTitle) {
                    // The next file moves up under the pointer, and that's not what
                    // a double-click meant to take.
                    guard NSApp.currentEvent?.isRepeatedClick != true else { return }
                    changes.discard(file, in: group)
                }
                .buttonStyle(.diffHeader(isDestructive: true))
                .fixedSize()
                .help("\(way.fileTitle) (\(RepositoryCommands.discardFileShortcut.symbols))")
            }
        }
    }

    /// How many conflicts are left, and what's next for them: asking the agent
    /// while there are some, and then marking the file resolved.
    @ViewBuilder private var conflictButtons: some View {
        if let conflicts, conflicts.total > 0 {
            let count = isUncommitted ? conflicts.left : conflicts.total
            Text(count == 0 ? "No conflicts left" : count == 1 ? "1 conflict" : "\(count) conflicts")
                .font(.system(size: 12))
                .foregroundStyle(count == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(Palette.red))
                .fixedSize()
                .padding(.horizontal, 4)
        }
        if let agent, let worktree = row.source.worktree, let left = conflicts?.left {
            AgentSplitButton(
                title: DiffPanel.resolveTitle(agent.named),
                agent: agent.named,
                look: .header,
                choice: AgentChoice(job: .resolve, worktree: worktree),
                help: DiffPanel.agentHelp(agent, worktree: worktree, left: left, squashingInto: files.isJJWorkspace ? changes.jjFixTarget() : nil)
            ) {
                changes.askAgent(agent, in: files.reader(row.key))
            }
            .fixedSize()
            // The icon opens its card on the press, so the row would take the
            // click that follows, and fold the file.
            .onTapGesture {}
        }
        if isUncommitted, !files.isJJWorkspace, conflicts?.left == 0 {
            Button("Mark Resolved") { changes.toggle(file, in: .conflicted) }
                .buttonStyle(.diffHeader(isNext: true))
                .fixedSize()
                .help("Mark Resolved (\(RepositoryCommands.stageShortcut.symbols))")
        }
    }

    /// The agent that can be asked about the file's conflicts, while there are some
    /// and none is at work on them.
    private var agent: GenerationSetup? {
        guard isUncommitted, row.group == .conflicted, changes.canAskAgentAboutConflicts, let conflicts, conflicts.left > 0,
              agentWork?.isWorking != true else { return nil }
        return agents?.generation()
    }

    /// The buttons that are right for a submodule, when a check isn't (decision
    /// 75), and for one that the refs card lists, which has no check.
    private var submoduleButtons: SubmoduleButtons? {
        if case .submodule = row.source, let commands = files.submoduleCommands {
            let file = files.reader(row.key)?.shownSubmodule ?? file
            return SubmoduleButtons(file: file, group: .unstaged, stage: { commands.stage(file) }, update: { commands.update(file) })
        }
        guard isUncommitted, let group = row.group, row.check == .unavailable else { return nil }
        let file = files.reader(row.key)?.shownSubmodule ?? file
        return SubmoduleButtons(file: file, group: group, stage: { changes.toggle(file, in: group) }, update: { changes.updateSubmodule(file) })
    }

    private var moreButton: some View {
        HoverIcon(size: 26) { Icon.ellipsis.image }
            .overlay { RefMenuArea(entries: [], opensOnClick: true, opener: menuOpener, entriesOnOpen: { entries }) }
            .help("More")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("More for \(file.path)")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { menuOpener.open() }
    }

    // MARK: Its menu

    private var entries: [RefMenu.Entry] {
        files.select(row.key)
        var groups: [[RefMenu.Entry]] = []
        if isUncommitted, row.group == .conflicted { groups.append(conflictEntries) }
        if files.canShowWholeFile(row) {
            groups.append([.option("Show whole file", isChecked: files.showsWholeFile(row.key)) { [files, key = row.key] in files.toggleWholeFile(key) }])
        }
        groups.append(fileMenu?(file) ?? [])
        var entries = Array(groups.filter { !$0.isEmpty }.joined(separator: [.divider]))
        guard isUncommitted, let group = row.group else { return entries }
        entries += changes.fileMenu(for: file, in: group)
        if !files.isJJWorkspace, let way = group.discarding(file) {
            entries += [.divider, .command(RefMenu.Title(way.menuTitle), isDestructive: true, shortcut: RefMenu.Shortcut(RepositoryCommands.discardFileShortcut)) { [changes] in
                changes.discard(file, in: group)
            }]
        }
        return entries
    }

    /// One side's whole version, for a file such as a lockfile where one side is
    /// right, and opening the file in the app that opens it (decision 60). Keeping
    /// a side and putting the conflicts back run git, so a jj workspace has neither
    /// (decision 153).
    private var conflictEntries: [RefMenu.Entry] {
        var entries: [RefMenu.Entry] = []
        if let agent {
            entries += [.command(RefMenu.Title("Resolve with \(agent.agent.name)")) { [changes, files, key = row.key] in
                changes.askAgent(agent, in: files.reader(key))
            }, .divider]
        }
        if !files.isJJWorkspace {
            if let sides = conflicts?.sides {
                entries += [
                    .command(RefMenu.Title("\(sides.ours.keepTitle) version")) { [changes, file] in changes.keep(.ours, of: file) },
                    .command(RefMenu.Title("\(sides.theirs.keepTitle) version")) { [changes, file] in changes.keep(.theirs, of: file) },
                ]
            }
            entries += [
                .command("Restore conflicts") { [changes, file] in changes.putConflictsBack(in: file) },
                .command("Mark resolved", shortcut: RefMenu.Shortcut(RepositoryCommands.stageShortcut)) { [changes, file] in changes.toggle(file, in: .conflicted) },
            ]
        }
        if let worktree = row.source.worktree {
            let url = URL(filePath: worktree).appending(path: file.path)
            if !entries.isEmpty { entries.append(.divider) }
            entries.append(.command(RefMenu.Title("Open in \(ConflictFileMenu.appName(opening: url) ?? "default app")")) { NSWorkspace.shared.open(url) })
        }
        return entries
    }

    // MARK: What an agent is doing about it

    /// What the agent asked about the file's conflicts is doing, or what came of
    /// it, which is part of the row, so that it's in view while its conflicts are.
    @ViewBuilder private var agentNote: some View {
        if let work = agentWork {
            AgentNote(
                work: work,
                squashesInto: files.isJJWorkspace ? changes.jjFixTarget() : nil,
                stop: { changes.stopAgent(for: file.path) },
                putBack: { changes.putConflictsBack(in: file) },
                close: { changes.forgetAgentWork(for: file.path) },
                tryAgain: agents?.generation(with: work.agent.id).map { setup in { changes.askAgent(setup, in: files.reader(row.key)) } }
            )
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { files.setExtraHeight($0, of: row.key) }
            .onDisappear { files.setExtraHeight(0, of: row.key) }
        }
    }
}

extension FileDiscard {
    /// What a menu calls discarding a file this way.
    var menuTitle: String {
        switch self {
        case .restore: "Discard file"
        case .trash: "Move to Trash"
        }
    }
}

extension Palette {
    /// Behind a file's row between the diffs, a step off the surface.
    static let band = gray(light: 0.965, dark: 0.165)
    static let selectedBand = gray(light: 0.905, dark: 0.235)
}

/// The check that stages a file, or every file (decision 189): an empty box, one
/// with a check, or one with a line for a file that's partly staged. The check and
/// the line have Commit's orange, since they mark what Commit takes, and so does
/// the outline once all of the file is staged. Under the pointer the box has a pale
/// fill of it, since the rest of the row does something else (decision 191).
struct FileCheckBox: View {
    let check: StackedFiles.Check
    /// What a click does, for its tooltip.
    let title: String
    /// What VoiceOver says, which also names the file.
    let label: String
    var shortcut: String? = RepositoryCommands.stageShortcut.symbols
    let toggle: () -> Void
    @State private var isHovering = false

    private static let shape = RoundedRectangle(cornerRadius: 4.5, style: .continuous)

    var body: some View {
        Button(action: toggle) {
            mark
                .frame(width: 16, height: 16)
                // Easier to hit than it looks.
                .padding(.vertical, 6)
                .contentShape(Rectangle().inset(by: -4))
                .onHover { isHovering = $0 }
        }
        .buttonStyle(.plain)
        .disabled(check == .unavailable)
        .help(check == .unavailable ? title : shortcut.map { "\(title) (\($0))" } ?? title)
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }

    @ViewBuilder private var mark: some View {
        switch check {
        case .off:
            box(outline: Self.outline)
        case .on:
            box(outline: Palette.action)
                .overlay { inside(.check) }
        case .partly:
            box(outline: Self.outline)
                .overlay { inside(.minus) }
        case .unavailable:
            Self.shape
                .strokeBorder(Self.outline, style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
        }
    }

    private func box(outline: Color) -> some View {
        Self.shape
            .fill(Palette.surface)
            .overlay { Self.shape.fill(isHovering ? Palette.actionHover : .clear) }
            .overlay { Self.shape.strokeBorder(outline, lineWidth: 1.25) }
    }

    private func inside(_ icon: Icon) -> some View {
        icon.image
            .font(.system(size: 9, weight: .black))
            .foregroundStyle(Palette.action)
    }

    private static let outline = Palette.gray(light: 0.72, dark: 0.42)

    private var value: String {
        switch check {
        case .off: "Not staged"
        case .on: "Staged"
        case .partly: "Partly staged"
        case .unavailable: "Can't be staged"
        }
    }
}

/// What's under the row of a file that has no diff to show: why there's none, or
/// what a submodule's pointer moves over.
struct StackedFileNote: View {
    struct Hosted: View {
        let key: StackedFiles.Key?
        let files: StackedFiles

        var body: some View {
            if let key {
                StackedFileNote(key: key, files: files)
                    .environment(\.self, files.environment)
            }
        }
    }

    let key: StackedFiles.Key
    let files: StackedFiles

    var body: some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { files.setHeight($0, ofNote: key) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Palette.surface)
    }

    @ViewBuilder private var content: some View {
        if let note = files.note(key) {
            Text(note.text)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(16)
        } else if case .submodule(let details) = files.reader(key)?.shown?.content {
            SubmoduleReportView(report: SubmoduleReport(details, path: key.path), scrolls: false)
        } else {
            Color.clear
                .frame(height: 48)
        }
    }
}
