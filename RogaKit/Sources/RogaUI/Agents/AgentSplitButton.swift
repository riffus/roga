import IconUI
import SwiftUI

/// A button that has the default agent do a job, cut in two by a thin line.
/// After the line is the agent's icon, which opens the agent popover under the
/// button, as a card, for choosing the agent, its model and its effort
/// (decisions 91, 139 and 192). Resolve in the diff's header, and Fix and Try
/// Again in a dialog use it. Describe in the message box looks the same, and
/// they all open the same popover.
///
/// It has the orange line around it that marks an agent's command
/// (decision 68), which lights while the card is open.
struct AgentSplitButton: View {
    enum Look {
        /// Plain words in the diff's header, as tall as the buttons beside them.
        case header
        /// A dialog's secondary button.
        case dialog
    }

    /// What the main part says.
    let title: AgentWords
    /// The agent a click runs.
    let agent: NamedAgent
    let look: Look
    let choice: AgentChoice
    /// What the main part's tooltip says, if anything.
    var help: String = ""
    var isEnabled = true
    let action: () -> Void
    @Environment(AgentProvider.self) private var agents: AgentProvider?
    @Environment(\.openSettings) private var openSettings
    @State private var isChoosing = false
    @State private var isHovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        HStack(spacing: 0) {
            Button {
                // A click while the card is open runs what was just picked
                // there, and closes it.
                isChoosing = false
                action()
            } label: {
                title.text
                    // A dialog's other buttons have 12 points.
                    .padding(.horizontal, look == .dialog ? 12 : BoxRow.wordPadding)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .help(help)
            .accessibilityLabel(title.spoken)
            Rectangle()
                .fill(SettingsColors.line)
                .frame(width: 1)
            AgentMarkButton(agent: agent, isEnabled: isEnabled, isChoosing: $isChoosing)
        }
        .buttonStyle(AgentSplitPartStyle())
        .font(look == .dialog ? .system(size: 13, weight: .medium) : .system(size: 12))
        .lineLimit(1)
        .foregroundStyle(Color.primary)
        .frame(height: 28)
        .background {
            if look == .dialog { shape.fill(DialogColors.secondaryButton) }
        }
        .clipShape(shape)
        .overlay {
            AgentOutline(shape: .outline(cornerRadius: cornerRadius), isEnabled: isEnabled, isHovering: isHovering, isLit: isChoosing)
        }
        .opacity(isEnabled ? 1 : 0.45)
        .disabled(!isEnabled)
        .onHover { isHovering = $0 }
        .fixedSize()
        // A card under the whole button, as Describe's is over it (decision
        // 139), on a dialog's sheet too. A press on either half while it's
        // open is the button's: the icon closes it, and the other half
        // runs what was picked.
        .cardPopover(isPresented: $isChoosing) {
            if let agents {
                AgentPopover(
                    agents: agents,
                    job: choice.job,
                    worktree: choice.worktree,
                    openAgentSettings: opensSettings ? { id in
                        isChoosing = false
                        openSettings(.agent(id))
                    } : nil
                )
            }
        }
    }

    private var cornerRadius: CGFloat {
        look == .dialog ? 9 : 7
    }

    /// Settings is a sheet on the window, which can't open over a dialog's, so
    /// the popover in a dialog leaves the agents' pages out of its ⋯ menus.
    private var opensSettings: Bool {
        look == .header
    }
}

/// What's after the thin line in a button that runs an agent: the agent's
/// icon, which says who a click on the words asks, and opens the choice of
/// another (decision 192).
struct AgentMarkButton: View {
    let agent: NamedAgent
    var isEnabled = true
    @Binding var isChoosing: Bool
    @State private var isHovering = false

    var body: some View {
        let isLit = isEnabled && (isHovering || isChoosing)
        Button {
            isChoosing.toggle()
        } label: {
            Group {
                if let icon = agent.icon {
                    BoxRow.icon(icon)
                        .foregroundStyle(isLit ? Color.primary : DialogColors.note)
                        .accessibilityHidden(true)
                } else {
                    // A custom agent has no icon, and the words name it.
                    BoxRow.chevron
                }
            }
            .padding(.horizontal, BoxRow.markPadding)
            .frame(maxHeight: .infinity)
            // Darker than the rest of the button, since nothing else says
            // that a click here does something of its own.
            .background(isLit ? Palette.buttonHover : .clear)
            .contentShape(Rectangle())
        }
        .opensOnPress($isChoosing)
        .disabled(!isEnabled)
        .onHover { isHovering = $0 }
        .help("Choose an Agent")
        .accessibilityLabel("Choose an Agent")
    }
}

/// Either half of an agent's split button, which only dims while it's pressed.
private struct AgentSplitPartStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension View {
    /// Hands `agents` to what a sheet shows, so that a dialog's agent button
    /// can open the agent popover, without depending on the sheet inheriting
    /// the window's environment.
    @ViewBuilder func agentProvider(_ agents: AgentProvider?) -> some View {
        if let agents {
            environment(agents)
        } else {
            self
        }
    }
}
