import AppKit
import SwiftUI
import Testing
@testable import HistoryUI
@testable import RogaUI

/// On macOS 15, SwiftUI draws some animations away from the main thread and
/// asks for their colors there. A color that can only be worked out on the main
/// actor stops the app, as the message box's edge did when someone clicked into
/// the box.
@Suite(.timeLimit(.minutes(1)))
struct PaletteTests {
    @Test func colorsCanBeWorkedOutAwayFromTheMainThread() async {
        #expect(await opacities(of: Palette.fieldFocus) == [0.62, 0.7])
        #expect(await opacities(of: Palette.fieldGlow) == [0.13, 0.17])
        #expect(await opacities(of: Palette.actionHover) == [0.14, 0.24])
        #expect(await opacities(of: Palette.buttonPressed) == [0.13, 0.20])
        #expect(await opacities(of: Palette.action) == [1, 1])
        #expect(await opacities(of: Palette.fieldEdge) == [1, 1])
        #expect(await opacities(of: SettingsColors.hover) == [0.05, 0.07])
        #expect(await opacities(of: DialogColors.appearanceColor(light: 0xE8590C, dark: 0xFFB27D)) == [1, 1])
        #expect(await opacities(of: Color(nsColor: TextShimmerView.color)) == [1, 1])
        #expect(await opacities(of: Color(nsColor: CommitRowView.selectionColor)) == [1, 1])
    }

    /// A color's opacity in light and in dark, worked out on another thread.
    /// It asks AppKit, since SwiftUI goes back to the main thread for a color
    /// on the macOS these tests run on.
    private func opacities(of color: Color) async -> [Double] {
        let color = NSColor(color)
        return await Task.detached {
            [NSAppearance.Name.aqua, .darkAqua].map { name in
                var opacity = -1.0
                NSAppearance(named: name)?.performAsCurrentDrawingAppearance {
                    opacity = Double(color.usingColorSpace(.sRGB)?.alphaComponent ?? -1)
                }
                return (opacity * 100).rounded() / 100
            }
        }.value
    }
}
