import AppKit
import SwiftUI

/// The sizes of a tooltip and the room around it.
enum TooltipMetrics {
    /// How wide the text gets before it wraps.
    static let textWidth: CGFloat = 280
    static let padding = EdgeInsets(top: 5, leading: 8, bottom: 6, trailing: 8)
    /// The radius of the 26-point buttons, the controls nearest a one-line
    /// tooltip's height.
    static let radius: CGFloat = 7
    static let lineSpacing: CGFloat = 2
    /// How far the tooltip is from the view it explains.
    static let gap: CGFloat = 6
    /// How close to the screen's edge a tooltip comes.
    static let screenMargin: CGFloat = 4
    /// The room around the tooltip in its window, for its shadow.
    static let shadowRoom: CGFloat = 8
}

/// The colors of a tooltip: the ink of a dialog's main button, which is
/// near-black in light mode and near-white in dark mode, with the words in
/// the other one.
enum TooltipColors {
    static let fill = gray(light: 0.102, dark: 0.925)
    static let text = gray(light: 1.0, dark: 0.086)
    /// The shortcut after the title.
    static let shortcut = text.opacity(0.6)
    /// The lines under the title.
    static let detail = text.opacity(0.78)
    static let shadow = Color.black.opacity(0.2)

    private static func gray(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { @Sendable appearance in
            NSColor(white: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light, alpha: 1)
        })
    }
}

/// What a tooltip's window shows: the tooltip on its ink, with room around
/// it for its shadow.
struct TooltipCard: View {
    let tooltip: Tooltip

    var body: some View {
        CappedWidth(maxWidth: TooltipMetrics.textWidth) {
            VStack(alignment: .leading, spacing: TooltipMetrics.lineSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(tooltip.title)
                        .font(.system(size: 12))
                    if let shortcut = tooltip.shortcut {
                        Text(verbatim: shortcut)
                            .font(.system(size: 12))
                            .foregroundStyle(TooltipColors.shortcut)
                            .fixedSize()
                    }
                }
                if let detail = tooltip.detail {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(TooltipColors.detail)
                }
            }
        }
        .foregroundStyle(TooltipColors.text)
        .multilineTextAlignment(.leading)
        .padding(TooltipMetrics.padding)
        .background {
            RoundedRectangle(cornerRadius: TooltipMetrics.radius, style: .continuous)
                .fill(TooltipColors.fill)
                .shadow(color: TooltipColors.shadow, radius: 3, y: 1.5)
        }
        .padding(TooltipMetrics.shadowRoom)
        // VoiceOver reads the view's help instead, as it does for a system
        // tooltip.
        .accessibilityHidden(true)
    }
}

/// Lays out its content at the width it wants, up to `maxWidth`, and wraps
/// it there, so that a short tooltip is as narrow as its words and a long
/// one is as tall as its lines.
struct CappedWidth: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let wanted = content.sizeThatFits(.unspecified)
        guard wanted.width > maxWidth else { return wanted }
        return content.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
