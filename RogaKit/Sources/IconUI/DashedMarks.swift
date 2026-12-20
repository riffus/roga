import SwiftUI

/// Lucide's branch drawn with a dashed line, for a branch that only remotes
/// have, which has no branch here (decision 135). The symbol can only be drawn
/// as it was made, so the dashed one is a path of its own.
public struct DashedBranchMark: View {
    /// How thick its line is in Lucide's 24-point box.
    public var lineWidth: Double

    public init(lineWidth: Double = 2.1) {
        self.lineWidth = lineWidth
    }

    public var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let scale = side / 24
            let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
            }
            // <line x1="6" x2="6" y1="3" y2="15"/> <circle cx="18" cy="6" r="3"/>
            // <circle cx="6" cy="18" r="3"/> <path d="M18 9a9 9 0 0 1-9 9"/>
            var path = Path()
            path.move(to: point(6, 3))
            path.addLine(to: point(6, 15))
            path.addEllipse(in: CGRect(origin: point(15, 3), size: CGSize(width: 6 * scale, height: 6 * scale)))
            path.addEllipse(in: CGRect(origin: point(3, 15), size: CGSize(width: 6 * scale, height: 6 * scale)))
            path.move(to: point(18, 9))
            path.addArc(center: point(9, 9), radius: 9 * scale, startAngle: .zero, endAngle: .degrees(90), clockwise: false)
            context.stroke(path, with: .foreground, style: StrokeStyle(
                lineWidth: lineWidth * scale,
                lineCap: .round,
                lineJoin: .round,
                dash: [3.2 * scale, 3.4 * scale]
            ))
        }
        .accessibilityHidden(true)
    }
}

/// Lucide's bookmark drawn with a dashed line, for a bookmark that only
/// remotes have in a jj workspace, where the dashed branch would say git's
/// word (decisions 135 and 143).
public struct DashedBookmarkMark: View {
    /// How thick its line is in Lucide's 24-point box.
    public var lineWidth: Double

    public init(lineWidth: Double = 2.1) {
        self.lineWidth = lineWidth
    }

    public var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let scale = side / 24
            let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
            }
            // <path d="M17 3a2 2 0 0 1 2 2v15a1 1 0 0 1-1.496.868l-4.512-2.578
            // a2 2 0 0 0-1.984 0l-4.512 2.578A1 1 0 0 1 5 20V5a2 2 0 0 1 2-2z"/>
            // Each arc starts with a line from where the one before it ended.
            var path = Path()
            path.move(to: point(7, 3))
            path.addArc(center: point(17, 5), radius: 2 * scale, startAngle: .degrees(-90), endAngle: .zero, clockwise: false)
            path.addArc(center: point(18, 20), radius: scale, startAngle: .zero, endAngle: .degrees(120), clockwise: false)
            path.addArc(center: point(12, 20), radius: 2 * scale, startAngle: .degrees(-60), endAngle: .degrees(-120), clockwise: true)
            path.addArc(center: point(6, 20), radius: scale, startAngle: .degrees(60), endAngle: .degrees(180), clockwise: false)
            path.addArc(center: point(7, 5), radius: 2 * scale, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            path.closeSubpath()
            context.stroke(path, with: .foreground, style: StrokeStyle(
                lineWidth: lineWidth * scale,
                lineCap: .round,
                lineJoin: .round,
                dash: [3.2 * scale, 3.4 * scale]
            ))
        }
        .accessibilityHidden(true)
    }
}
