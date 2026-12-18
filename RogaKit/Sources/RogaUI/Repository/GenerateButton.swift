import AgentEngine
import IconUI
import SwiftUI

/// The Describe button beside Commit in the row inside the message box
/// (decisions 41, 98, 186 and 192). It says Describe while the box is empty, or
/// Describe All while nothing is staged and Commit would take every change, and
/// Rewrite once the box has words for the agent to start from. The agent's icon
/// in front of the words says which agent a click runs. It's cut in two by a
/// thin line, as Commit is, and the chevron after the line opens the agent
/// popover, as a card over the button, for choosing the agent, its model and
/// its effort (decision 197).
///
/// It has a gray edge at rest, as a button does, and the orange line that
/// marks an agent's command (decision 68) takes its place for the pointer and
/// while the popover is open.
struct GenerateButton<Choices: View>: View {
    /// The agent a click runs.
    let agent: NamedAgent
    /// Whether the box has text, which the agent then rewrites rather than
    /// starting afresh.
    let rewrites: Bool
    /// Whether it's only the word, for a row that's short of room. The agent is
    /// then chosen from the Changes menu.
    var isCompact = false
    /// Whether it describes every change, since nothing is staged and Commit
    /// would take them all.
    var describesAll = false
    /// Whether it describes a jj workspace's working copy (decision 157).
    var describes = false
    let readiness: MessageGenerator.Readiness
    @Binding var isChoosing: Bool
    let generate: () -> Void
    @ViewBuilder let choices: () -> Choices
    @State private var isHovering: Bool

    /// - Parameter isHovering: Whether it starts out with the pointer over it,
    ///   for pictures of it.
    init(
        agent: NamedAgent,
        rewrites: Bool,
        isCompact: Bool = false,
        describesAll: Bool = false,
        describes: Bool = false,
        readiness: MessageGenerator.Readiness,
        isChoosing: Binding<Bool>,
        isHovering: Bool = false,
        generate: @escaping () -> Void,
        @ViewBuilder choices: @escaping () -> Choices
    ) {
        self.agent = agent
        self.rewrites = rewrites
        self.isCompact = isCompact
        self.describesAll = describesAll
        self.describes = describes
        self.readiness = readiness
        _isChoosing = isChoosing
        _isHovering = State(initialValue: isHovering)
        self.generate = generate
        self.choices = choices
    }

    private var isEnabled: Bool { readiness == .ready }

    /// Whether the orange line shows, which it does for the pointer and while
    /// the popover it opens is there.
    private var isRaised: Bool { isEnabled && (isHovering || isChoosing) }
    @State private var isHoveringWords = false

    var body: some View {
        let title = Self.title(agent: agent, rewrites: rewrites, isCompact: isCompact, describesAll: describesAll, describes: describes)
        let shape = RoundedRectangle(cornerRadius: BoxRow.cornerRadius, style: .continuous)
        HStack(spacing: 0) {
            Button(action: generate) {
                title.text
                    .lineLimit(1)
                    .padding(.leading, title.icons.isEmpty ? BoxRow.wordPadding : BoxRow.iconPadding)
                    .padding(.trailing, BoxRow.wordPadding)
                    .frame(maxHeight: .infinity)
                    .background(isHoveringWords && isEnabled ? Palette.buttonHover : .clear)
                    .contentShape(Rectangle())
            }
            .onHover { isHoveringWords = $0 }
            // The tooltip goes outside what's disabled, since it's what says
            // why the button can't be pressed.
            .disabled(!isEnabled)
            .help(Self.help(agent: agent, rewrites: rewrites, readiness: readiness, describesAll: describesAll, describes: describes))
            .accessibilityLabel(title.spoken)
            if !isCompact {
                Rectangle()
                    .fill(Palette.fieldEdge)
                    .frame(width: 1)
                AgentChoiceButton(isEnabled: isEnabled, isChoosing: $isChoosing)
            }
        }
        .buttonStyle(BoxToolStyle())
        .font(.system(size: BoxRow.fontSize))
        .foregroundStyle(isEnabled ? Color.primary : DialogColors.note)
        .frame(height: BoxRow.toolHeight)
        .clipShape(shape)
        .overlay {
            if !isRaised { shape.strokeBorder(Palette.fieldEdge, lineWidth: 1) }
        }
        .overlay {
            AgentOutline(shape: .outline(cornerRadius: BoxRow.cornerRadius), showsLine: isRaised, isEnabled: isEnabled, isHovering: isHovering, isLit: isChoosing)
        }
        .onHover { isHovering = $0 }
        .fixedSize()
        // A card, as the branch row's popovers are (decision 139), over the
        // whole button and lined up with it, since the message box is near
        // the window's bottom. A press on either half while it's open is the
        // button's: the chevron closes it, and Describe runs what was picked.
        .cardPopover(isPresented: $isChoosing, placement: .above) {
            choices()
        }
    }
}

extension GenerateButton {
    /// What the main button says: Rewrite once the box has words, and otherwise
    /// Describe, or Describe All when that's every change. In a jj workspace it
    /// says Describe, whatever's in the box, since the agent's words go on the
    /// change rather than in the box (decision 157). The icon in front says which
    /// agent a click runs (decision 161). A custom agent has no icon, so Describe
    /// names it instead until the row is short of room, and Rewrite stays a word.
    /// Short of room, it's only the word, without All, which Commit beside it
    /// says, or the icon.
    static func title(agent: NamedAgent, rewrites: Bool, isCompact: Bool, describesAll: Bool = false, describes: Bool = false) -> AgentWords {
        var title = rewrites && !describes
            ? AgentWords(icon: agent.icon, words: "Rewrite", spoken: "Rewrite with \(agent.shortName)")
            : AgentWords(button: describesAll && !describes ? "Describe All" : "Describe", running: agent)
        if isCompact {
            title.icons = []
            title.words = rewrites && !describes ? "Rewrite" : "Describe"
        }
        return title
    }

    /// How wide the button is with those words: the icon and the words, and
    /// unless they're alone, the thin line and the chevron, with the room
    /// around them.
    static func width(agent: NamedAgent, rewrites: Bool, isCompact: Bool, describesAll: Bool = false, describes: Bool = false) -> CGFloat {
        let title = title(agent: agent, rewrites: rewrites, isCompact: isCompact, describesAll: describesAll, describes: describes)
        let words = title.width(size: BoxRow.fontSize, weight: .regular) + BoxRow.wordPadding
            + (title.icons.isEmpty ? BoxRow.wordPadding : BoxRow.iconPadding)
        if isCompact { return words }
        return words + 1 + 2 * BoxRow.markPadding + BoxRow.chevronSize
    }

    /// What the main button's tooltip says: why it can't run when there's
    /// nothing to describe or a rebase has stopped, and otherwise what a click does. While
    /// the box is busy for a while, as when a commit is being made, it leaves
    /// out the shortcut, which can't run yet either.
    static func help(agent: NamedAgent, rewrites: Bool, readiness: MessageGenerator.Readiness, describesAll: Bool = false, describes: Bool = false) -> String {
        let words = describes
            ? "Describe the working copy with \(agent.name)"
            : rewrites ? "Rewrite the commit message with \(agent.name) using the current draft"
            : describesAll ? "Describe all changes with \(agent.name)" : "Describe the changes with \(agent.name)"
        switch readiness {
        case .ready:
            return "\(words) (\(RepositoryCommands.generateMessageShortcut.symbols))"
        case .nothingStaged:
            return "Stage changes to describe them"
        case .nothingChanged:
            return describes ? "Edit files to describe the working copy" : "Edit files to describe the changes"
        case .rebasing:
            return "Finish the rebase to describe changes"
        case .busy:
            return words
        }
    }
}

/// Whether the message box shows the Describe button, and how (decision 41).
enum GenerateButtonState: Equatable {
    /// Agents are off, no agent can be used, or an agent is writing
    /// already, and Stop is in its place.
    case hidden
    /// `describesAll` is whether it describes every change, since nothing is
    /// staged (decision 192). `describes` is whether it describes a jj
    /// workspace's working copy, where it doesn't say Rewrite (decision 157).
    case shown(agent: NamedAgent, rewrites: Bool, readiness: MessageGenerator.Readiness, describesAll: Bool = false, describes: Bool = false)

    init(agent: NamedAgent?, hasText: Bool, isWriting: Bool, readiness: MessageGenerator.Readiness, describesAll: Bool = false, describes: Bool = false) {
        guard let agent, !isWriting else {
            self = .hidden
            return
        }
        self = .shown(agent: agent, rewrites: hasText && !describes, readiness: readiness, describesAll: describesAll, describes: describes)
    }
}
