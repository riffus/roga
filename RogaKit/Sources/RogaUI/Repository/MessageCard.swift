import SwiftUI

/// The message box at the top of the pane beside history, over the files it's
/// about (decision 189), as a card with an outline. It scrolls away with them,
/// and then the row over the files has how it begins, and Commit (`HeldMessage`).
struct MessageCard: View {
    let model: RepositoryModel

    /// As round as the cards that open from its buttons.
    private static let cornerRadius = CardPopoverMetrics.cornerRadius
    /// The space around it.
    private static let margin: CGFloat = 10

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        CommitBox(composer: model.composer, isCard: true) {
            model.selectedChanges.askForFocus()
        }
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(shape)
        .overlay { shape.strokeBorder(CardPopoverMetrics.line) }
        .overlay {
            // The light goes around the card while an agent writes in it, as it
            // goes along the box's edge under the files (decision 68).
            if model.composer.generator.isWriting {
                AgentOutline(shape: .outline(cornerRadius: Self.cornerRadius), showsLine: false, isWorking: true)
            }
        }
        .padding(Self.margin)
    }
}

/// The message once its card has scrolled away: how it begins, and Commit. A
/// click on the words goes back up to the card, with the keyboard in it.
struct HeldMessage: View {
    let composer: CommitComposer
    /// Whether Commit says only its verb, where there's little room.
    let isShort: Bool
    @State private var isHovering = false

    var body: some View {
        let subject = composer.shownMessage.prefix { !$0.isNewline }
        HStack(spacing: 8) {
            Button(action: composer.askForFocus) {
                Text(subject.isEmpty ? composer.placeholder : String(subject))
                    .font(.system(size: 13, weight: subject.isEmpty ? .regular : .semibold))
                    .foregroundStyle(subject.isEmpty ? .secondary : .primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isHovering ? Palette.buttonHover : .clear)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { isHovering = $0 }
            .help("Edit the Message")
            .accessibilityLabel("Edit the Message")
            .accessibilityValue(String(subject))
            if case .writing(let writing) = composer.generator.phase {
                CommitBoxStopWriting(writing: writing, stop: composer.generator.stop)
            } else if composer.isSlow {
                CommitBoxStopCommitting(stop: composer.stop)
            } else {
                CommitButton(composer: composer, isShort: isShort)
            }
        }
    }
}
