import AgentEngine
import IconUI
import SwiftUI

/// The Describe button beside Commit in the row inside the message box
/// (decisions 41, 98, 186 and 192). It says Describe while the box is empty, or
/// Describe All while nothing is staged and Commit would take every change, and
/// Rewrite once the box has words for the agent to start from. After the word
/// comes the agent's icon, where another button has a chevron. It says which
/// agent a click on the word runs, and a click on it opens the agent popover, as
/// a card over the button, for choosing the agent, its model and its effort.
///
/// It's as flat as the rest of the row until the pointer arrives
/// (decision 180). The agent's icon is what marks it as an agent's command at
/// rest, and the orange line that marks every such command (decision 68)
/// comes with the pointer, along with the gray and the thin line that cuts it
/// in two.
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
    /// Whether the pointer is over the agent's icon.
    @State private var isHoveringAgent = false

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

    /// Whether its edges show, which they do for the pointer and while the
    /// popover it opens is there.
    private var isRaised: Bool { isEnabled && (isHovering || isChoosing) }

    var body: some View {
        let title = Self.title(agent: agent, rewrites: rewrites, isCompact: isCompact, describesAll: describesAll, describes: describes)
        HStack(spacing: 0) {
            Button(action: generate) {
                Text(title.words)
                    .lineLimit(1)
                    .padding(.leading, BoxRow.padding)
                    .padding(.trailing, isCompact ? BoxRow.padding : Self.wordGap)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            // The tooltip goes outside what's disabled, since it's what says
            // why the button can't be pressed.
            .disabled(!isEnabled)
            .help(Self.help(agent: agent, rewrites: rewrites, readiness: readiness, describesAll: describesAll, describes: describes))
            .accessibilityLabel(title.spoken)
            if !isCompact {
                Rectangle()
                    .fill(isRaised ? SettingsColors.line : .clear)
                    .frame(width: 1)
                Button {
                    isChoosing.toggle()
                } label: {
                    agentMark
                        .padding(.leading, Self.agentGap)
                        .padding(.trailing, BoxRow.padding)
                        .frame(maxHeight: .infinity)
                        // Darker than the rest of the button, since nothing else
                        // says that a click here does something of its own.
                        .background(isEnabled && (isHoveringAgent || isChoosing) ? Palette.buttonHover : .clear)
                        .contentShape(Rectangle())
                }
                .opensOnPress($isChoosing)
                .disabled(!isEnabled)
                .onHover { isHoveringAgent = $0 }
                .help("Choose an Agent")
                .accessibilityLabel("Choose an Agent")
            }
        }
        .buttonStyle(BoxToolStyle())
        .font(.system(size: BoxRow.fontSize))
        .foregroundStyle(isEnabled ? Color.primary : DialogColors.note)
        .frame(height: BoxRow.toolHeight)
        .background(isRaised ? DialogColors.card : .clear)
        .clipShape(RoundedRectangle(cornerRadius: BoxRow.cornerRadius, style: .continuous))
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

    /// The agent's icon, or a chevron for a custom agent, which has none and is
    /// named beside it.
    @ViewBuilder private var agentMark: some View {
        if let icon = agent.icon {
            BoxRow.icon(icon)
                .foregroundStyle(isEnabled && (isHoveringAgent || isChoosing) ? Color.primary : DialogColors.note)
                .accessibilityHidden(true)
        } else {
            BoxRow.chevron
        }
    }

    /// The room on either side of the thin line before the agent's icon.
    private static var wordGap: CGFloat { 5 }
    private static var agentGap: CGFloat { 7 }
}

extension GenerateButton {
    /// What the main button says: Rewrite once the box has words, and otherwise
    /// Describe, or Describe All when that's every change. In a jj workspace it
    /// says Describe, whatever's in the box, since the agent's words go on the
    /// change rather than in the box (decision 157). The icon after it says which
    /// agent a click runs (decision 161). A custom agent has no icon, so Describe
    /// names it instead until the row is short of room, and Rewrite stays a word.
    /// Short of room, it doesn't say All either, which Commit beside it does.
    static func title(agent: NamedAgent, rewrites: Bool, isCompact: Bool, describesAll: Bool = false, describes: Bool = false) -> AgentWords {
        if rewrites, !describes { return AgentWords(icons: [], words: "Rewrite", spoken: "Rewrite with \(agent.shortName)") }
        let word = describesAll && !describes ? "Describe All" : "Describe"
        let named = "\(word) with \(agent.shortName)"
        return AgentWords(icons: [], words: isCompact ? "Describe" : agent.icon == nil ? named : word, spoken: named)
    }

    /// How wide the button is with those words: the words, and unless they're
    /// alone, the thin line and the agent's icon or the chevron, with the room
    /// around them.
    static func width(agent: NamedAgent, rewrites: Bool, isCompact: Bool, describesAll: Bool = false, describes: Bool = false) -> CGFloat {
        let words = BoxRow.width(title(agent: agent, rewrites: rewrites, isCompact: isCompact, describesAll: describesAll, describes: describes).words)
        if isCompact { return 2 * BoxRow.padding + words }
        return 2 * BoxRow.padding + words + wordGap + 1 + agentGap + (agent.icon == nil ? BoxRow.chevronSize : BoxRow.iconSize)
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
