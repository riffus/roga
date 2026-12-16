import SwiftUI

/// The message once its box has scrolled away, in the row over the files: how it
/// begins, and Commit (decision 189). A click on the words goes back up to the
/// box, with the keyboard in it.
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
