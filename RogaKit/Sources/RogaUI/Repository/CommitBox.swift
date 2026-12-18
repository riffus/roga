import AgentEngine
import AppKit
import GitCore
import IconUI
import SwiftUI

/// The message of the next commit, laid out the way an agent app's prompt is
/// (decision 180): one text box, with the first line in bold, the way the
/// commit panel will show it, and one row under the text (`BoxRow`). The row
/// starts with how much is uncommitted, which opens what can be done with all
/// of it, then whether the commit is a new one or amends and the shield for
/// signing, and ends in what there is to do: Describe, and Commit, whose chevron
/// has Commit and Push (decision 192). It's over the files in the pane beside
/// history (decision 189), where the row under it has how much is uncommitted,
/// and otherwise the foot of the panel under the files (decision 30), where the
/// line over it is its only edge. There it fills the fifth of the panel it's
/// given, and grows past that as it fills.
///
/// Over the files it's a field of its own, a rounded box with an edge inside
/// the pane, so that it asks to be typed in (decision 197). While the cursor is
/// in it, the edge turns the brand's orange, with a pale ring of it outside.
///
/// Whatever's running shows where it was started, with Stop in that button's
/// place. While an agent writes (decision 41), Describe turns into Stop and the
/// box waits with gray bars in place of its text, and while hooks or signing take
/// a while, Commit turns into Stop. Whatever's worth a sentence, such as a
/// force push, a warning or a failure, shows at the top of the box with its
/// own fix beside it, so that the row stays put.
struct CommitBox: View {
    @Bindable var composer: CommitComposer
    /// Whether it's at the top of the pane, over the files (decision 189), rather
    /// than at the foot of the panel under them.
    var isOverFiles = false
    /// Gives the keyboard back to the list of files.
    let leave: () -> Void
    /// The room the text needs.
    @State private var textHeight = 0.0
    /// Whether the popover for choosing the agent is open.
    @State private var isChoosingAgent = false
    /// How wide the row of buttons is, which decides how much their words say.
    @State private var rowWidth = 0.0
    /// Whether the cursor is in the text, in the window that has the keyboard.
    @State private var isFocused = false
    /// The agents, which every window has, though a view that's tested on its
    /// own may not.
    @Environment(AgentProvider.self) private var agents: AgentProvider?
    @Environment(\.openSettings) private var openSettings
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    /// The repository and the list, for who the commit goes out as
    /// (decision 105), which a view that's tested on its own may not have.
    @Environment(ListedRepository.self) private var repository: ListedRepository?
    @Environment(RepositoryList.self) private var list: RepositoryList?

    /// Three lines, and then about half of an ordinary window's panel.
    private static let shortest = 48.0
    private static let tallest = 240.0
    /// How much room the gray bars take while an agent writes.
    private static let barsHeight = 48.0
    /// How tall the row of buttons under the text is.
    private static let rowHeight = Double(BoxRow.height)
    /// How far the text is from the panel's sides, which lines it up with the
    /// names of the files above it, or from the field's edge over the files.
    private var textInset: Double { isOverFiles ? 13 : 14 }
    /// How far a warning's or a failure's fill is from the box's sides.
    private static let topInset = 8.0
    /// The room between the field and the pane's sides, over the files.
    static let fieldMargin = 10.0
    static let fieldCornerRadius = 12.0

    private var generator: MessageGenerator { composer.generator }

    private var generateButton: GenerateButtonState {
        GenerateButtonState(
            agent: agents?.defaultAgent.flatMap { agents?.named($0) },
            // What the box shows, which during a rebase is the message of the
            // commit it stopped on rather than the draft underneath.
            hasText: !composer.shownMessage.allSatisfy(\.isWhitespace),
            isWriting: generator.isWriting,
            readiness: generator.readiness,
            describesAll: composer.commitsEverything,
            // jj has no staging area, so an agent describes the working copy's
            // whole change there (decision 157).
            describes: composer.isJJWorkspace
        )
    }

    var body: some View {
        Group {
            if isOverFiles {
                field
            } else {
                content
                    .background(Palette.surface)
                    // What's over it has a line of its own.
                    .overlay(alignment: .top) {
                        Rectangle()
                            .fill(Palette.separator)
                            .frame(height: 1)
                    }
                    // The light goes along the box's edge while an agent writes
                    // in it (decision 68), which is the line over it.
                    .overlay {
                        if generator.isWriting {
                            AgentOutline(shape: .topLine, showsLine: false, isWorking: true)
                        }
                    }
            }
        }
        .onAppear {
            guard composer.takesFocusAsItShows else { return }
            composer.takesFocusAsItShows = false
            // Once its text view is in the window.
            Task { composer.askForFocus() }
        }
        .onChange(of: composer.focusRequests) { composer.takesFocusAsItShows = false }
        // A popover whose button has gone, as when the menu started an agent,
        // shouldn't come back with the button.
        .onChange(of: generateButton == .hidden) { _, isHidden in
            if isHidden { isChoosingAgent = false }
        }
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            // A fix for a conflict isn't described: it goes into the change
            // where the conflict starts (decision 145).
            if composer.isJJWorkspace, let fix = composer.jjFix() {
                JJFixBox(fix: fix, canRun: composer.jjEdits?.canRun == true, squash: composer.squashFix, cancel: composer.cancelResolving)
            } else {
                top
                editor
                row
            }
        }
    }

    /// The box over the files, inside an edge that's orange while the cursor
    /// is in it or an agent writes there. The light goes around it while the
    /// agent writes (decision 68).
    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: Self.fieldCornerRadius, style: .continuous)
        let isWriting = generator.isWriting
        let isLit = isFocused || isWriting
        return content
            .background(Palette.surface, in: shape)
            .overlay {
                shape.strokeBorder(isLit ? Palette.fieldFocus : Palette.fieldEdge, lineWidth: 1)
            }
            .background {
                // Outside the edge, in the room between it and the pane's sides.
                if isFocused, !isWriting {
                    RoundedRectangle(cornerRadius: Self.fieldCornerRadius + Self.glowWidth, style: .continuous)
                        .strokeBorder(Palette.fieldGlow, lineWidth: Self.glowWidth)
                        .padding(-Self.glowWidth)
                }
            }
            .overlay {
                if isWriting {
                    AgentOutline(shape: .outline(cornerRadius: Self.fieldCornerRadius), showsLine: false, isWorking: true)
                }
            }
            .animation(reducesMotion ? nil : .easeOut(duration: 0.15), value: isLit)
            .padding(Self.fieldMargin)
            .background(Palette.surface)
    }

    /// How wide the pale ring outside the field's edge is.
    private static let glowWidth = 3.0

    // MARK: The top of the box

    /// What would go wrong with a commit made now, for who it goes out as or
    /// how it's signed (decision 103).
    private var identityProblem: CommitIdentity.Problem? {
        // jj writes changes as its own user, which git's settings don't say.
        guard !composer.isJJWorkspace, list != nil else { return nil }
        return repository?.identity?.problem
    }

    /// Whether anything shows above the text.
    private var hasTop: Bool {
        if composer.note != nil || identityProblem != nil { return true }
        if case .failed = composer.phase { return true }
        switch generator.phase {
        case .failed: return true
        case .written(let written): return written.filesChanged
        case .idle, .writing: return false
        }
    }

    /// What's worth knowing about the commit, above the text: a sentence about
    /// it, what would go wrong, and why a commit or an agent didn't get
    /// through, each with its own way on.
    @ViewBuilder private var top: some View {
        if hasTop {
            VStack(alignment: .leading, spacing: 6) {
                if let note = composer.note {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, textInset - Self.topInset)
                }
                if let identityProblem, let repository, let list {
                    CommitBoxIdentityWarning(problem: identityProblem, repository: repository, list: list)
                }
                if case .failed(let output) = composer.phase {
                    CommitFailure(output: output, canSkipHooks: composer.canSkipHooks) {
                        composer.commit(skippingHooks: true)
                    }
                }
                switch generator.phase {
                case .failed(let failure):
                    CommitBoxGenerateFailure(
                        failure: failure,
                        canTryAgain: generator.readiness == .ready && agents?.generation(with: failure.agent.id) != nil,
                        tryAgain: { generator.generate(with: agents?.generation(with: failure.agent.id)) },
                        openSettings: { openSettings(.page(.agents)) }
                    )
                case .written(let written) where written.filesChanged:
                    Text(MessageGenerator.filesChangedNote)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, textInset - Self.topInset)
                default:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.topInset)
            .padding(.top, 10)
        }
    }

    // MARK: The text

    private var editor: some View {
        let isWriting = generator.isWriting
        let fitted = min(max(textHeight, Self.shortest), Self.tallest)
        let least = isWriting ? max(fitted, Self.barsHeight) : fitted
        return ZStack(alignment: .topLeading) {
            // The text view stays while an agent writes, so that its undo and the
            // keyboard's place in it are still there afterward. It's hidden from
            // VoiceOver too, which would otherwise read the text from before
            // under bars that say the message is being written.
            MessageEditor(
                text: Binding { composer.shownMessage } set: { composer.message = $0 },
                isEditable: !composer.isMessageReadOnly,
                focusRequests: composer.focusRequests,
                textHeight: $textHeight,
                leave: leave,
                isCovered: isWriting,
                isFocused: $isFocused,
                label: RepositoryWords(isJJ: composer.isJJWorkspace).messageTitle,
                replacedTextMotion: reducesMotion ? nil : ChangesSplit.motion
            )
            .opacity(isWriting ? 0 : 1)
            .accessibilityHidden(isWriting)
            if isWriting {
                CommitBoxBars()
            } else {
                if composer.shownMessage.isEmpty {
                    Text(composer.placeholder)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                        .allowsHitTesting(false)
                }
                if composer.subjectLength > 0 {
                    let isLong = composer.subjectLength > CommitComposer.subjectLimit
                    Text(composer.subjectLength, format: .number)
                        .font(.system(size: 11, weight: isLong ? .semibold : .regular))
                        .monospacedDigit()
                        .foregroundStyle(isLong ? Palette.red : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .allowsHitTesting(false)
                        .accessibilityLabel("The first line has \(composer.subjectLength) characters")
                }
            }
        }
        // As tall as the text needs, or more when the panel gives the box more
        // room than that (`ChangesSplit`).
        .frame(minHeight: least, idealHeight: least, maxHeight: .infinity)
        .padding(.horizontal, textInset)
        .padding(.top, hasTop ? 8 : isOverFiles ? 11 : 12)
        .padding(.bottom, 4)
    }

    // MARK: The row of buttons

    /// What the commit is made of and how at the left, and what there is to do
    /// at the right, in the order it's done: Describe, then Commit. Their words
    /// get shorter, a step at a time, when the row is short of room
    /// (`BoxRowFit`), and in the narrowest panels those two go onto a line of
    /// their own.
    private var row: some View {
        // The row under the box says it there.
        let count = isOverFiles ? nil : composer.changeCount
        let fit = rowFit(count)
        return Group {
            if fit.isStacked {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: BoxRow.spacing) { leading(fit, count) }
                    HStack(spacing: BoxRow.gap) {
                        Spacer(minLength: 0)
                        trailing(fit)
                    }
                }
                .padding(.vertical, 6)
            } else {
                HStack(spacing: BoxRow.gap) {
                    HStack(spacing: BoxRow.spacing) { leading(fit, count) }
                    Spacer(minLength: 0)
                    trailing(fit)
                }
                .frame(height: Self.rowHeight)
            }
        }
        .buttonStyle(BoxToolStyle())
        .font(.system(size: BoxRow.fontSize))
        .padding(.leading, rowLeading)
        .padding(.trailing, rowTrailing)
        // As wide as the box, whatever its buttons would like, so that the
        // width measured is the room there is, and too much never widens it.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { rowWidth = $0 }
    }

    @ViewBuilder private func leading(_ fit: BoxRowFit, _ count: ChangeCount?) -> some View {
        if composer.isSlow {
            Text("Waiting for hooks or signing…")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .padding(.leading, BoxRow.padding)
        } else {
            if let count {
                ChangeCountMenu(count: count, composer: composer, fit: fit)
            }
            if let kind = composer.kind {
                CommitKindMenu(kind: kind, composer: composer, fit: fit)
            }
            if showsSigning, let repository, let list {
                CommitSigningButton(identity: repository.identity, repository: repository, list: list)
            }
        }
    }

    /// jj signs changes as its own settings say, when it writes them rather
    /// than in a commit, so a jj workspace's box doesn't say.
    private var showsSigning: Bool {
        !composer.isJJWorkspace && repository != nil && list != nil
    }

    @ViewBuilder private func generate(_ fit: BoxRowFit) -> some View {
        // Before Rewrite, so that it comes and goes without moving anything.
        if case .written(let written) = generator.phase {
            CommitBoxUndo(written: written, isIcon: fit.isUndoIcon, undo: generator.undo)
        }
        if case .shown(let agent, let rewrites, let readiness, let describesAll, let describes) = generateButton, let agents {
            GenerateButton(
                agent: agent,
                rewrites: rewrites,
                isCompact: fit.isGenerateShort,
                describesAll: describesAll,
                describes: describes,
                readiness: readiness,
                isChoosing: $isChoosingAgent
            ) {
                // A click on it while the popover is open runs what was
                // just picked there, and closes it.
                isChoosingAgent = false
                generator.generate(with: agents.generation())
            } choices: {
                AgentPopover(
                    agents: agents,
                    job: describes ? .describe(hasDraft: composer.hasDescriptionDraft) : .generate(hasDraft: composer.hasMessage),
                    worktree: composer.worktree,
                    openAgentSettings: { id in
                        isChoosingAgent = false
                        openSettings(.agent(id))
                    }
                )
            }
        }
    }

    @ViewBuilder private func trailing(_ fit: BoxRowFit) -> some View {
        if composer.isSlow {
            CommitBoxStopCommitting(stop: composer.stop)
        } else {
            if case .writing(let writing) = generator.phase {
                CommitBoxStopWriting(writing: writing, stop: generator.stop)
            } else {
                generate(fit)
            }
            CommitButton(composer: composer, isShort: fit.isCommitShort)
        }
    }

    /// How far the row's first button and its last are from the box's sides.
    /// The first one's words, which start inside its fill, line up with the
    /// message over them.
    private var rowLeading: Double { textInset - Double(BoxRow.padding) }
    private var rowTrailing: Double { isOverFiles ? 6 : 7 }

    /// The widest way of saying the row that fits.
    private func rowFit(_ count: ChangeCount?) -> BoxRowFit {
        BoxRowFit.widest(in: rowWidth - rowLeading - rowTrailing) { fit in
            // The words about hooks are cut short rather than measured.
            if composer.isSlow { return [] }
            var widths: [CGFloat] = []
            if let count { widths.append(ChangeCountMenu.width(count, fit: fit)) }
            if let kind = composer.kind { widths.append(CommitKindMenu.width(kind, fit: fit)) }
            if showsSigning {
                widths.append(CommitSigningButton.width(IdentityException(repository?.identity, defaultIdentity: list?.defaultIdentity)))
            }
            return widths
        } trailing: { fit in
            if composer.isSlow { return [CommitBoxStopCommitting.width] }
            var widths: [CGFloat] = []
            if case .writing = generator.phase {
                widths.append(CommitBoxStopWriting.width)
            } else {
                if case .written = generator.phase { widths.append(CommitBoxUndo.width(isIcon: fit.isUndoIcon)) }
                if case .shown(let agent, let rewrites, _, let describesAll, let describes) = generateButton, agents != nil {
                    widths.append(GenerateButton<EmptyView>.width(agent: agent, rewrites: rewrites, isCompact: fit.isGenerateShort, describesAll: describesAll, describes: describes))
                }
            }
            let action = composer.action
            widths.append(CommitButton.width(title: fit.isCommitShort ? action.shortTitle : action.title, hasMenu: composer.hasMoreWaysToCommit))
            return widths
        }
    }
}

/// Commit at the right of the box's row, filled with the brand's orange while
/// a click would run, and cut by a thin line from a chevron with the rest of
/// the Changes menu's group: Commit and Push, or a jj workspace's own ways on
/// (decision 98). Amend isn't there, since the row has a place for it
/// (decision 180). The chevron is gray with Commit while its menu has nothing
/// to choose, and in ink while it does, as with New Change.
struct CommitButton: View {
    @Bindable var composer: CommitComposer
    /// Whether it says only its verb, for a row that's short of room.
    let isShort: Bool
    /// Whether the pointer is over the chevron.
    @State private var isHoveringMenu = false

    private static let height = BoxRow.toolHeight
    private static let cornerRadius = BoxRow.cornerRadius

    /// How wide it is with those words: the words and their padding, and the
    /// thin line and the chevron with its own.
    static func width(title: String, hasMenu: Bool) -> CGFloat {
        RowWords.width(title, size: BoxRow.fontSize) + 2 * BoxRow.wordPadding + (hasMenu ? 1 + BoxRow.chevronSize + 2 * BoxRow.markPadding : 0)
    }

    var body: some View {
        let action = composer.action
        let canChoose = composer.canChooseMoreWaysToCommit
        HStack(spacing: 0) {
            Button {
                composer.commit()
            } label: {
                Text(isShort ? action.shortTitle : action.title)
                    .lineLimit(1)
                    .padding(.horizontal, BoxRow.wordPadding)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .disabled(!action.isEnabled)
            .help("\(action.title) (\(RepositoryCommands.commitShortcut.symbols))")
            .accessibilityLabel(action.title)
            if composer.hasMoreWaysToCommit {
                Rectangle()
                    .fill(action.isEnabled ? Color.white.opacity(0.32) : SettingsColors.line)
                    .frame(width: 1)
                Menu {
                    CommitMenuItems(composer: composer)
                } label: {
                    BoxRow.icon(.dropdown, size: BoxRow.chevronSize, weight: .semibold)
                        .foregroundStyle(action.isEnabled ? Color.white : (canChoose ? Color.primary : Color.secondary))
                        .padding(.horizontal, BoxRow.markPadding)
                        .frame(height: Self.height)
                        // On gray, the pointer over it fills it the way it
                        // fills any button, which the orange doesn't need.
                        .background(isHoveringMenu && canChoose && !action.isEnabled ? Palette.buttonHover : Color.clear)
                        .contentShape(Rectangle())
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .disabled(!canChoose)
                .onHover { isHoveringMenu = $0 }
                .help(composer.isJJWorkspace ? "Describe, or New Change" : "Commit and Push")
                .accessibilityLabel("More Ways to Commit")
            }
        }
        .buttonStyle(CommitButtonPartStyle())
        .font(.system(size: BoxRow.fontSize, weight: .medium))
        .foregroundStyle(action.isEnabled ? Color.white : Color.secondary)
        .frame(height: Self.height)
        .background {
            RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .fill(action.isEnabled ? Palette.actionFill : Palette.selection)
        }
        .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .fixedSize()
    }
}

/// What the Working Copy panel has in the message box's place while a jj
/// workspace's working copy is a fix for a conflict: what to do, then Cancel
/// at the left of the row and Squash into the change at the right, in the
/// orange Commit has, since that's how the fix gets in (decision 145).
private struct JJFixBox: View {
    let fix: JJFix
    let canRun: Bool
    let squash: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Resolving \(fix.start.letters)")
                    .font(.system(size: 12, weight: .semibold))
                Text(fix.text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            // Lined up with the message's text, and the row with its buttons.
            .padding(.horizontal, 14)
            .padding(.top, 10)
            HStack(spacing: 6) {
                Button("Cancel", action: cancel)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(canRun ? Color.primary : Color.secondary)
                    .disabled(!canRun)
                    .help("Go back to where the working copy was and abandon the fix")
                Spacer(minLength: 12)
                // It waits for an agent resolving conflicts in the fix
                // (decision 153).
                let canSquash = canRun && fix.agentAtWork == nil
                Button(action: squash) {
                    Text("Squash into \(fix.start.letters)")
                        .lineLimit(1)
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(CommitButtonPartStyle())
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(canSquash ? Color.white : Color.secondary)
                .background {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(canSquash ? Palette.actionFill : Palette.selection)
                }
                .fixedSize()
                .disabled(!canSquash)
                .help(fix.squashHelp)
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .frame(height: 38)
            .padding(.bottom, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Either part of Commit, which dims a little while pressed. Its colors already
/// say when it can't be pressed, so unlike the plain style it doesn't dim then.
private struct CommitButtonPartStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

/// The items behind Commit's chevron, which are the Changes menu's own group for
/// making the commit, with the same keys, in the sentence case of a menu in the
/// window. Amend is in the row's menu of its own.
struct CommitMenuItems: View {
    let composer: CommitComposer

    var body: some View {
        let action = composer.action
        Button(action.menuTitle) { composer.commit() }
            .keyboardShortcut(RepositoryCommands.commitShortcut)
            .disabled(!action.isEnabled)
        if composer.isJJWorkspace {
            // Describe is to a change what Amend is to a commit, so it has
            // Amend's keys.
            Button("Describe") { composer.describe() }
                .keyboardShortcut(RepositoryCommands.amendShortcut)
                .disabled(!composer.canDescribe)
            Divider()
            Button("New change") { composer.startChange() }
                .disabled(!composer.canStartChange)
        } else {
            Button("Commit and push") { composer.commitAndPush() }
                .keyboardShortcut(RepositoryCommands.commitAndPushShortcut)
                .disabled(!action.isEnabled || composer.stoppedWork != nil)
        }
    }
}

/// What Describe turns into while an agent writes: the sidebar's windows at
/// work, Stop and the seconds so far, with the agent's line around it lit.
/// Stop gives the box back as it was.
struct CommitBoxStopWriting: View {
    let writing: MessageGenerator.Writing
    let stop: () -> Void

    private static let markSize: CGFloat = 14
    /// Room for the seconds of nearly any message, so that what's after the
    /// button stays put as they count up.
    private static let secondsWidth = BoxRow.width("00 s")

    static let width = 2 * BoxRow.padding + markSize + BoxRow.gap + BoxRow.width("Stop") + BoxRow.gap + secondsWidth

    var body: some View {
        Button(action: stop) {
            HStack(spacing: BoxRow.gap) {
                AgentMark(state: .working, size: Self.markSize)
                Text("Stop")
                TimelineView(.periodic(from: writing.since, by: 1)) { context in
                    Text(Self.seconds(since: writing.since, now: context.date))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(minWidth: Self.secondsWidth, alignment: .leading)
                }
            }
            .padding(.horizontal, BoxRow.padding)
            .frame(height: BoxRow.toolHeight)
            .contentShape(Rectangle())
        }
        .background(DialogColors.card, in: RoundedRectangle(cornerRadius: BoxRow.cornerRadius, style: .continuous))
        .overlay {
            AgentOutline(shape: .outline(cornerRadius: BoxRow.cornerRadius), isLit: true)
        }
        .help(writing.describes ? "Stop describing and leave the description as it was" : "Stop describing and restore the previous message")
        .accessibilityLabel("Stop Describing")
        // Without the seconds, which would be read again each time they
        // change.
        .accessibilityValue(MessageGenerator.writingWords(writing.agent, since: writing.since, now: writing.since))
        .fixedSize()
    }

    /// The seconds so far, from the first whole one, as the line under the box
    /// used to count them.
    static func seconds(since: Date, now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(since))
        return seconds >= 1 ? "\(seconds) s" : ""
    }
}

/// What Commit turns into while hooks or signing take a while: a spinner and
/// Stop, which stops the commit as it would a hook that's hung.
struct CommitBoxStopCommitting: View {
    let stop: () -> Void

    static let width: CGFloat = 78

    var body: some View {
        Button(action: stop) {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text("Stop")
            }
            .padding(.leading, 9)
            .padding(.trailing, 11)
            .frame(height: BoxRow.toolHeight)
            .contentShape(Rectangle())
        }
        .font(.system(size: BoxRow.fontSize, weight: .medium))
        .background(DialogColors.card, in: RoundedRectangle(cornerRadius: BoxRow.cornerRadius, style: .continuous))
        .help("Stop the Commit")
        .accessibilityLabel("Stop the Commit")
        .fixedSize()
    }
}

/// Undo beside Rewrite, once an agent has written the message: the sidebar's dot
/// for what finished and the word, or an arrow where the row is short of room.
/// Its tooltip says who wrote the message and how fast.
struct CommitBoxUndo: View {
    let written: MessageGenerator.Written
    let isIcon: Bool
    let undo: () -> Void

    private static let markSize: CGFloat = 12

    static func width(isIcon: Bool) -> CGFloat {
        isIcon ? BoxRow.iconWidth : 2 * BoxRow.padding + markSize + BoxRow.gap + BoxRow.width("Undo")
    }

    var body: some View {
        Button(action: undo) {
            Group {
                if isIcon {
                    BoxRow.icon(.undo2, size: 14)
                        .frame(width: BoxRow.iconWidth, height: BoxRow.toolHeight)
                        .overlay(alignment: .topTrailing) {
                            AgentMark(state: .finished, size: 10)
                                .padding(1)
                        }
                } else {
                    HStack(spacing: BoxRow.gap) {
                        AgentMark(state: .finished, size: Self.markSize)
                        Text("Undo")
                    }
                    .padding(.horizontal, BoxRow.padding)
                    .frame(height: BoxRow.toolHeight)
                }
            }
            .contentShape(Rectangle())
        }
        .modifier(BoxToolFill())
        .foregroundStyle(Palette.action)
        .help("\(MessageGenerator.writtenWords(written)) Restore the previous commit message.")
        .accessibilityLabel("Undo")
        .accessibilityHint(MessageGenerator.writtenWords(written))
        .fixedSize()
    }
}

/// Where the text goes while an agent writes it: three gray bars, as long as
/// lines of a message might be.
private struct CommitBoxBars: View {
    var body: some View {
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: 0) {
                bar(proxy.size.width * 0.78)
                    .padding(.top, 6)
                bar(proxy.size.width * 0.92)
                    .padding(.top, 12)
                bar(proxy.size.width * 0.6)
                    .padding(.top, 6)
            }
        }
        .frame(height: 48, alignment: .top)
        .accessibilityElement()
        .accessibilityLabel("Describing the changes")
    }

    private func bar(_ width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(DialogColors.card)
            .frame(width: width, height: 8)
    }
}

/// The fill behind a failure at the top of the box: the red of a failure, faint
/// enough to read gray words on.
private let failureFill = Palette.red.opacity(0.09)

/// Why an agent didn't write a message, at the top of the box. The message stays
/// as it was. What the agent printed is folded away, since the sentence above it
/// usually says enough.
private struct CommitBoxGenerateFailure: View {
    let failure: MessageGenerator.Failure
    let canTryAgain: Bool
    let tryAgain: () -> Void
    let openSettings: () -> Void
    @State private var showsOutput = false

    var body: some View {
        // Each line wraps in a narrow panel rather than losing its end.
        VStack(alignment: .leading, spacing: 4) {
            let title = MessageGenerator.failureTitle(failure.agent, describes: failure.describes)
            title.text
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(title.spoken)
            Text(failure.message)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let output = failure.output {
                Button {
                    showsOutput.toggle()
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Chevron(pointsDown: showsOutput)
                            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                        MessageGenerator.outputTitle(failure.agent).text
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .accessibilityLabel(showsOutput ? "Hide \(failure.agent.name) output" : "Show \(failure.agent.name) output")
                if showsOutput {
                    ScrollView {
                        Text(output)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 96)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Side by side when they fit, and one over the other when they don't.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { actions }
                VStack(alignment: .leading, spacing: 4) { actions }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Palette.action)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(failureFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    @ViewBuilder private var actions: some View {
        Button("Try Again", action: tryAgain)
            .disabled(!canTryAgain)
        Button("Agent Settings…", action: openSettings)
    }
}

/// What git or a hook printed when a commit didn't go through, at the top of the
/// box, with Skip Hooks under it when a hook could have been why. A failing hook
/// is routine, so it says so here rather than in an alert, and the message stays.
private struct CommitFailure: View {
    let output: String
    let canSkipHooks: Bool
    let skipHooks: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("The commit didn't go through")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.red)
            ScrollView {
                Text(output)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 96)
            .fixedSize(horizontal: false, vertical: true)
            if canSkipHooks {
                Button("Skip Hooks", action: skipHooks)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Palette.action)
                    .help("git commit --no-verify")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(failureFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
    }
}

/// A text view that can be asked for the keyboard before it's in a window, as
/// when the box shows because someone is about to write in it. It says when
/// the cursor comes and goes, which is while it has the keyboard in the window
/// that has it, as AppKit's focus ring is.
final class MessageTextView: NSTextView {
    private var takesKeyboardInWindow = false
    /// Called with whether the cursor is in it, each time that changes.
    var focusChanged: ((Bool) -> Void)?
    private var isFocused = false
    private var keyObservers: [NSObjectProtocol] = []

    func takeKeyboard() {
        takesKeyboardInWindow = window?.makeFirstResponder(self) == nil
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        for observer in keyObservers { NotificationCenter.default.removeObserver(observer) }
        keyObservers = []
        guard let newWindow else { return }
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            keyObservers.append(NotificationCenter.default.addObserver(forName: name, object: newWindow, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFocus() }
            })
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if takesKeyboardInWindow, window != nil { takeKeyboard() }
        updateFocus()
    }

    override func becomeFirstResponder() -> Bool {
        let becomes = super.becomeFirstResponder()
        // The window makes it first responder after this returns.
        DispatchQueue.main.async { [weak self] in self?.updateFocus() }
        return becomes
    }

    override func resignFirstResponder() -> Bool {
        let resigns = super.resignFirstResponder()
        DispatchQueue.main.async { [weak self] in self?.updateFocus() }
        return resigns
    }

    func updateFocus() {
        let isFocused = window.map { $0.isKeyWindow && $0.firstResponder === self } ?? false
        guard isFocused != self.isFocused else { return }
        self.isFocused = isFocused
        focusChanged?(isFocused)
    }
}

/// The text view for a commit's message. It's AppKit's rather than SwiftUI's, to
/// put the first line in bold as it's typed, and to leave Tab for moving on.
struct MessageEditor: NSViewRepresentable {
    @Binding var text: String
    let isEditable: Bool
    let focusRequests: Int
    @Binding var textHeight: Double
    let leave: () -> Void
    /// Whether something else is drawn in its place, as the gray bars are
    /// while an agent writes. VoiceOver then skips the text view, which still
    /// has the text from before, since AppKit doesn't skip a view for being
    /// see-through.
    var isCovered = false
    /// Whether the cursor is in it, for a box that shows where it is.
    var isFocused: Binding<Bool>? = nil
    /// What VoiceOver calls it: Commit Message, or Description in a jj workspace.
    var label = "Commit Message"
    /// How the height changes for text that comes from elsewhere, such as the
    /// message Amend brings in. Typing changes it at once, to keep up with the text.
    var replacedTextMotion: Animation?

    private static let subjectAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
        .foregroundColor: NSColor.labelColor,
    ]
    private static let bodyAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13),
        .foregroundColor: NSColor.labelColor,
    ]

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        makeScrollView(coordinator: context.coordinator)
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        update(scrollView, coordinator: context.coordinator)
    }

    /// What `makeNSView` makes, which tests call without SwiftUI's context.
    func makeScrollView(coordinator: Coordinator) -> NSScrollView {
        let textView = MessageTextView(usingTextLayoutManager: false)
        textView.delegate = coordinator
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        // A commit's message is plain text that other tools read.
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        // No Writing Tools, whose Write with Siri bubble macOS 27 puts at the
        // cursor in an empty text view. The Describe button writes messages.
        textView.writingToolsBehavior = .none
        textView.setAccessibilityLabel(label)

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.documentView = textView
        coordinator.textView = textView
        textView.focusChanged = { [weak coordinator] isFocused in
            coordinator?.parent.isFocused?.wrappedValue = isFocused
        }
        textView.string = text
        coordinator.styleText()
        return scrollView
    }

    /// What `updateNSView` does, which tests call without SwiftUI's context.
    func update(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.parent = self
        guard let textView = coordinator.textView else { return }
        if textView.isEditable != isEditable {
            textView.isEditable = isEditable
            textView.textColor = isEditable ? .labelColor : .secondaryLabelColor
        }
        if textView.isAccessibilityElement() == isCovered {
            textView.setAccessibilityElement(!isCovered)
            scrollView.setAccessibilityElement(!isCovered)
        }
        let isNewText = textView.string != text
        if isNewText {
            coordinator.replaceText(with: text)
        }
        if focusRequests != coordinator.focusRequests {
            coordinator.focusRequests = focusRequests
            textView.takeKeyboard()
        }
        // A new width can change how many lines there are. New text has been
        // measured already, on its way to a height that glides.
        if !isNewText {
            coordinator.measure()
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MessageEditor
        weak var textView: MessageTextView?
        var focusRequests: Int
        /// Whether the text view is taking text from the binding, which it
        /// then doesn't need to give back.
        private var isReplacing = false

        init(_ parent: MessageEditor) {
            self.parent = parent
            focusRequests = parent.focusRequests
        }

        func textDidChange(_ notification: Notification) {
            guard let textView, !isReplacing else { return }
            parent.text = textView.string
            styleText()
            measure()
        }

        /// Puts in text that comes from elsewhere, such as an agent's message,
        /// the message of the commit Amend replaces, or nothing once a commit
        /// is made, as one edit that Command-Z takes back, the way the note's
        /// Undo does.
        ///
        /// Setting the text view's string instead would leave its undo steps
        /// for the text that was there, and undoing those on other text mixes
        /// the two up, or throws when the old text was longer.
        func replaceText(with text: String) {
            guard let textView, let storage = textView.textStorage else { return }
            let whole = NSRange(location: 0, length: storage.length)
            // A text view that can't be edited refuses every change, so it
            // can be edited for this one, as when a rebase's message shows.
            let isEditable = textView.isEditable
            textView.isEditable = true
            isReplacing = true
            // Typing before and after it are steps of their own.
            textView.breakUndoCoalescing()
            if textView.shouldChangeText(in: whole, replacementString: text) {
                storage.replaceCharacters(in: whole, with: text)
                textView.didChangeText()
            } else {
                // The text view registers its undo steps with its storage,
                // and none of them fit the new text.
                textView.string = text
                textView.undoManager?.removeAllActions(withTarget: storage)
            }
            textView.breakUndoCoalescing()
            isReplacing = false
            textView.isEditable = isEditable
            styleText()
            measure(motion: parent.replacedTextMotion)
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            updateTypingAttributes()
        }

        /// Puts the first line in bold.
        func styleText() {
            guard let textView, let storage = textView.textStorage else { return }
            let text = storage.string as NSString
            let subject = text.lineRange(for: NSRange(location: 0, length: 0))
            storage.beginEditing()
            storage.setAttributes(MessageEditor.bodyAttributes, range: NSRange(location: 0, length: text.length))
            storage.setAttributes(MessageEditor.subjectAttributes, range: subject)
            storage.endEditing()
            updateTypingAttributes()
        }

        private func updateTypingAttributes() {
            guard let textView else { return }
            let text = textView.string as NSString
            let subject = text.lineRange(for: NSRange(location: 0, length: 0))
            let location = textView.selectedRange().location
            let isOnSubject = location < subject.upperBound || (location == subject.upperBound && !text.substring(with: subject).hasSuffix("\n"))
            textView.typingAttributes = isOnSubject ? MessageEditor.subjectAttributes : MessageEditor.bodyAttributes
        }

        /// Says how much room the text needs, once SwiftUI has finished updating.
        func measure(motion: Animation? = nil) {
            guard let textView, let manager = textView.layoutManager, let container = textView.textContainer else { return }
            manager.ensureLayout(for: container)
            let height = Double(manager.usedRect(for: container).height)
            guard abs(height - parent.textHeight) > 0.5 else { return }
            Task { @MainActor [parent] in
                withAnimation(motion) { parent.textHeight = height }
            }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                // git's habit is a blank line after the subject, so the first Return
                // leaves one, and the body starts right there.
                let text = textView.string as NSString
                let selection = textView.selectedRange()
                guard selection.length == 0, selection.location == text.length,
                      !text.contains("\n"), text.length > 0 else { return false }
                textView.insertText("\n\n", replacementRange: selection)
                return true
            case #selector(NSResponder.insertTab(_:)):
                textView.window?.selectNextKeyView(nil)
                return true
            case #selector(NSResponder.insertBacktab(_:)):
                textView.window?.selectPreviousKeyView(nil)
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.leave()
                return true
            default:
                return false
            }
        }
    }
}
