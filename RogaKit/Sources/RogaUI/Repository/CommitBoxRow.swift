import GitCore
import IconUI
import RepositoryEngine
import SwiftUI

/// How the row of buttons under the message is drawn (decision 180). Only
/// Commit is filled. Everything else is words or an icon with nothing around
/// them until the pointer arrives, the way an agent app's prompt has them, so
/// that the row reads as one line of settings that ends in what they're for.
enum BoxRow {
    /// How tall the row is, and everything in it.
    static let height: CGFloat = 42
    static let toolHeight: CGFloat = 28
    static let cornerRadius: CGFloat = 8
    static let fontSize: CGFloat = 12.5
    /// The room at either end of a button, inside its fill.
    static let padding: CGFloat = 8
    /// The room on either side of the words in Describe and Commit, the two
    /// buttons that a thin line cuts in two, and on either side of the mark
    /// after that line.
    static let wordPadding: CGFloat = 11
    /// The room before an agent's icon, at the start of its button.
    static let iconPadding: CGFloat = 9
    static let markPadding: CGFloat = 7
    /// Between the words, the icon and the chevron in one button.
    static let gap: CGFloat = 6
    /// Between two buttons.
    static let spacing: CGFloat = 3
    static let iconSize: CGFloat = 13
    static let chevronSize: CGFloat = 10
    /// How wide an icon is on its own.
    static let iconWidth: CGFloat = 28

    /// What a chevron adds to a button.
    static let chevronRoom = gap + chevronSize

    static func width(_ words: String) -> CGFloat {
        RowWords.width(words, size: fontSize, weight: .regular)
    }

    /// One of Roga's icons, `size` points wide, since its 24-point grid comes
    /// to 1.128 times the font's size.
    static func icon(_ icon: Icon, size: CGFloat = iconSize, weight: Font.Weight = .medium) -> some View {
        icon.image
            .font(.system(size: size / 1.128, weight: weight))
            .frame(width: size)
    }

    static var chevron: some View {
        icon(.dropdown, size: chevronSize, weight: .semibold)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }
}

/// How wide words are in the system font, for deciding what the message box's
/// row has room for. SwiftUI draws `.system(size:weight:)` in the same font.
enum RowWords {
    static func width(_ words: String, size: CGFloat, weight: NSFont.Weight = .medium) -> CGFloat {
        let font = NSFont.systemFont(ofSize: size, weight: weight)
        return (words as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
    }
}

/// How much the row's words say. The row gives them up one at a time as it
/// gets short of room, and each button keeps an icon or a number, so that
/// nothing it does is ever missing (decision 180).
struct BoxRowFit: Equatable {
    /// Undo as an arrow.
    var isUndoIcon = false
    /// Commit without its count, which the message's placeholder still says.
    var isCommitShort = false
    /// The count without its chevron.
    var isCountPlain = false
    /// New and Amend, without "commit" or which one.
    var isKindShort = false
    /// The lines added and removed, without how many files.
    var isCountShort = false
    /// New as an icon.
    var isKindIcon = false
    /// Describe or Rewrite alone, without All or the agent's icon. It's last,
    /// since choosing an agent is then only in the Changes menu.
    var isGenerateShort = false
    /// Describe and Commit on a line of their own.
    var isStacked = false

    static let widestFirst: [BoxRowFit] = {
        var fits = [BoxRowFit()]
        for step in [\BoxRowFit.isUndoIcon, \.isCommitShort, \.isCountPlain, \.isKindShort, \.isCountShort, \.isKindIcon, \.isGenerateShort] {
            var next = fits[fits.count - 1]
            next[keyPath: step] = true
            fits.append(next)
        }
        return fits
    }()

    /// The widest way of saying the row that fits in `room`. When none does,
    /// what's at the right goes onto a line of its own, and each line says as
    /// much as fits it, or as little as it can, which is then cut short.
    ///
    /// - Parameters:
    ///   - leading: How wide each button at the left is, said that way.
    ///   - trailing: How wide each button at the right is, said that way: Undo,
    ///     Describe and Commit.
    static func widest(in room: CGFloat, leading: (BoxRowFit) -> [CGFloat], trailing: (BoxRowFit) -> [CGFloat]) -> BoxRowFit {
        guard room > 0 else { return BoxRowFit() }
        func width(_ buttons: [CGFloat], spacing: CGFloat) -> CGFloat {
            buttons.reduce(0, +) + CGFloat(max(buttons.count - 1, 0)) * spacing
        }
        func start(_ fit: BoxRowFit) -> CGFloat { width(leading(fit), spacing: BoxRow.spacing) }
        func end(_ fit: BoxRowFit) -> CGFloat { width(trailing(fit), spacing: BoxRow.gap) }
        if let fit = widestFirst.first(where: { start($0) + BoxRow.gap + end($0) <= room }) { return fit }
        let shortest = widestFirst[widestFirst.count - 1]
        var fit = widestFirst.first { start($0) <= room } ?? shortest
        let second = widestFirst.first { end($0) <= room } ?? shortest
        fit.isUndoIcon = second.isUndoIcon
        fit.isCommitShort = second.isCommitShort
        fit.isGenerateShort = second.isGenerateShort
        fit.isStacked = true
        return fit
    }
}

/// The gray under one of the row's buttons, around the whole button or menu,
/// while the pointer is over it or what it opens is open.
struct BoxToolFill: ViewModifier {
    /// Whether it's filled without the pointer too, for a choice that isn't
    /// the usual one.
    var isOn = false
    @State private var isHovering = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: BoxRow.cornerRadius, style: .continuous)
                    .fill(isHovering && isEnabled ? Palette.buttonHover : isOn ? Palette.hover : .clear)
            }
            .onHover { isHovering = $0 }
            .fixedSize()
    }
}

/// One of the row's buttons, which dims a little while pressed. Its colors
/// already say when it can't be, so unlike the plain style it doesn't dim
/// then.
struct BoxToolStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

// MARK: The count

/// How much is uncommitted: how many files, each counted once, and the lines
/// added and removed in them, staged, unstaged or untracked.
struct ChangeCount: Equatable {
    var files: Int
    var added: Int
    var removed: Int

    init(files: Int, added: Int, removed: Int) {
        self.files = files
        self.added = added
        self.removed = removed
    }

    /// Nil while nothing is uncommitted.
    init?(_ changes: WorktreeChanges) {
        guard changes.fileCount > 0 else { return nil }
        files = changes.fileCount
        added = 0
        removed = 0
        for group in WorktreeChanges.Group.allCases {
            for lines in changes[group].lazy.compactMap(\.lines) {
                added += lines.added
                removed += lines.removed
            }
        }
    }

    var filesWords: String {
        files == 1 ? "1 file" : "\(files.formatted()) files"
    }

    /// How many of the files are staged, as the row over the files says it
    /// after the lines (decision 197), or nil while none are.
    func stagedWords(_ staged: Int) -> String? {
        guard staged > 0 else { return nil }
        return staged >= files ? "all staged" : "\(staged.formatted()) staged"
    }

    /// Whether any lines changed, which they don't in a file that's only been
    /// renamed, or in a picture.
    var hasLines: Bool { added + removed > 0 }

    /// What VoiceOver says for it.
    var spoken: String {
        hasLines ? "\(filesWords), \(added.formatted()) lines added and \(removed.formatted()) removed" : filesWords
    }
}

/// How much is uncommitted, at the start of the message box's row, where an
/// agent app's prompt has its plus (decision 180). It opens a menu of what can
/// be done with all of it: stage, unstage, stash and discard.
struct ChangeCountMenu: View {
    let count: ChangeCount
    let composer: CommitComposer
    let fit: BoxRowFit

    static func width(_ count: ChangeCount, fit: BoxRowFit) -> CGFloat {
        let lines = count.hasLines ? BoxRow.width("+\(count.added.formatted())") + BoxRow.gap + BoxRow.width("−\(count.removed.formatted())") : 0
        let chevron = fit.isCountPlain ? 0 : BoxRow.chevronRoom
        if fit.isCountShort, count.hasLines { return 2 * BoxRow.padding + lines + chevron }
        return 2 * BoxRow.padding + BoxRow.width(count.filesWords) + (count.hasLines ? BoxRow.gap + lines : 0) + chevron
    }

    var body: some View {
        Menu {
            items
        } label: {
            HStack(spacing: BoxRow.gap) {
                if !fit.isCountShort || !count.hasLines {
                    Text(count.filesWords)
                }
                if count.hasLines {
                    LineCounts(added: count.added, removed: count.removed)
                }
                if !fit.isCountPlain { BoxRow.chevron }
            }
            .lineLimit(1)
            .padding(.horizontal, BoxRow.padding)
            .frame(height: BoxRow.toolHeight)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .modifier(BoxToolFill())
        .help(composer.isJJWorkspace ? "Squash or Discard Changes" : "Stage, Stash or Discard Changes")
        .accessibilityLabel("Changed Files")
        .accessibilityValue(count.spoken)
    }

    @ViewBuilder private var items: some View {
        let changes = composer.changes
        if composer.isJJWorkspace {
            Button("Squash into parent") { composer.squashChanges() }
                .disabled(!composer.canRunJJ)
        } else {
            // No shortcuts on these two: the Changes menu's Stage All has
            // them, and it leaves untracked files alone, as its heading does.
            Button("Stage all") { changes.stageEverything() }
                .disabled(changes.loaded.map { $0.unstaged.isEmpty && $0.untracked.isEmpty } ?? true)
            Button("Unstage all") { changes.unstageEverything() }
                .disabled(changes.loaded?.staged.isEmpty ?? true)
            Divider()
            Button("Stash changes") { composer.stash() }
                .keyboardShortcut(RepositoryCommands.stashShortcut)
                .disabled(!composer.canStash())
        }
        Divider()
        Button("Discard all changes…", role: .destructive) { changes.askToDiscardEverything() }
            .keyboardShortcut(RepositoryCommands.discardAllShortcut)
            .disabled(!changes.canDiscardEverything())
    }
}

// MARK: New or Amend

/// What kind of commit the box makes: a new one, or one that takes the place
/// of the commit `HEAD` is on, which a menu chooses (decision 180). Amend has
/// a gray fill, since it's the one to notice.
struct CommitKindMenu: View {
    let kind: CommitComposer.Kind
    let composer: CommitComposer
    let fit: BoxRowFit

    private static func isIcon(_ kind: CommitComposer.Kind, _ fit: BoxRowFit) -> Bool {
        fit.isKindIcon && kind == .new
    }

    static func width(_ kind: CommitComposer.Kind, fit: BoxRowFit) -> CGFloat {
        if isIcon(kind, fit) { return BoxRow.iconWidth }
        return 2 * BoxRow.padding + BoxRow.width(fit.isKindShort ? kind.shortTitle : kind.title)
            + (hasMenu(kind) && !fit.isKindIcon ? BoxRow.chevronRoom : 0)
    }

    /// Before the first commit there's nothing to amend, so it only says so.
    private static func hasMenu(_ kind: CommitComposer.Kind) -> Bool { kind != .first }

    private var isAmending: Bool {
        if case .amend = kind { true } else { false }
    }

    var body: some View {
        if Self.hasMenu(kind) {
            Menu {
                Toggle(CommitComposer.Kind.new.title, isOn: Binding { !composer.isAmending } set: { _ in composer.setAmending(false) })
                Toggle(CommitComposer.Kind.amendItem, isOn: Binding { composer.isAmending } set: { _ in composer.setAmending(true) })
                    .keyboardShortcut(RepositoryCommands.amendShortcut)
            } label: {
                label
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .foregroundStyle(composer.canToggleAmend ? Color.primary : Color.secondary)
            .disabled(!composer.canToggleAmend)
            .modifier(BoxToolFill(isOn: isAmending))
            .help("New Commit or Amend (\(RepositoryCommands.amendShortcut.symbols))")
            .accessibilityLabel("Kind of Commit")
            .accessibilityValue(kind.title)
        } else {
            label
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }

    private var label: some View {
        HStack(spacing: BoxRow.gap) {
            if Self.isIcon(kind, fit) {
                BoxRow.icon(.commit, size: 15)
                    .foregroundStyle(.secondary)
            } else {
                Text(fit.isKindShort ? kind.shortTitle : kind.title)
                    .lineLimit(1)
                if Self.hasMenu(kind), !fit.isKindIcon { BoxRow.chevron }
            }
        }
        .padding(.horizontal, Self.isIcon(kind, fit) ? 0 : BoxRow.padding)
        .frame(width: Self.isIcon(kind, fit) ? BoxRow.iconWidth : nil, height: BoxRow.toolHeight)
        .contentShape(Rectangle())
    }
}

// MARK: Signing

/// Whether the commit will be signed, as a shield at the end of the row's
/// tools, which opens who it goes out as and how it's signed (decision 180).
/// The tooltip says both. For someone other than the global identity, a person
/// in the email's tint comes before the shield, as in the title row. The
/// shield itself is gray, since a tint on it would look like something's
/// wrong, and it's amber only when a commit would go wrong, which the top of
/// the box then says in words.
struct CommitSigningButton: View {
    /// Nil until git config has answered, when the button keeps its place.
    let identity: CommitIdentity?
    let repository: ListedRepository
    let list: RepositoryList
    @State private var isEditing = false

    private static let shieldSize: CGFloat = 15
    private static let personSize: CGFloat = 14
    private static let personGap: CGFloat = 4

    static func width(_ exception: IdentityException?) -> CGFloat {
        BoxRow.iconWidth + (exception?.someoneElse == nil ? 0 : personSize + personGap)
    }

    static func icon(_ identity: CommitIdentity) -> Icon {
        if identity.problem != nil { return .shieldAlert }
        return identity.signs ? .shield : .shieldOff
    }

    var body: some View {
        if let identity {
            let words = IdentityWords(identity: identity)
            let exception = IdentityException(identity, defaultIdentity: list.defaultIdentity)
            Button {
                isEditing = true
            } label: {
                HStack(spacing: Self.personGap) {
                    if let someone = exception?.someoneElse {
                        BoxRow.icon(.user, size: Self.personSize, weight: .semibold)
                            .foregroundStyle(IdentityTint.color(for: someone) ?? .secondary)
                    }
                    BoxRow.icon(Self.icon(identity), size: Self.shieldSize)
                        .foregroundStyle(exception?.problem == nil ? Color.secondary : AgentColors.warn)
                }
                .frame(width: Self.width(exception), height: BoxRow.toolHeight)
                .contentShape(Rectangle())
            }
            .opensOnPress($isEditing)
            .modifier(BoxToolFill(isOn: isEditing))
            .help(words.tooltip)
            .accessibilityLabel("Commit Identity")
            .accessibilityValue(words.spoken)
            // Over the row, since the message box is near the window's bottom.
            .cardPopover(isPresented: $isEditing, placement: .above, takesKeys: true) {
                IdentityPopover(repository: repository, list: list) { isEditing = false }
            }
        } else {
            Color.clear
                .frame(width: Self.width(nil), height: BoxRow.toolHeight)
                .accessibilityHidden(true)
        }
    }
}
