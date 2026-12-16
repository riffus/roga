import AppKit
import DiffUI
import GitCore
import QuartzCore

/// Times each step of scrolling on the main thread, from moving the text until
/// the window has drawn, the way `roga-bench diff` does, so the two compare.
final class Benchmark {
    let window: NSWindow
    private let clock = ContinuousClock()

    init(window: NSWindow) { self.window = window }

    static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }

    static func footprint() -> Int {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? Int(info.ri_phys_footprint >> 20) : 0
    }

    func draw() {
        window.displayIfNeeded()
        CATransaction.flush()
    }

    /// One change, timed until it's drawn, then a wait for the rest of a 60 Hz frame.
    func step(_ change: () -> Void) async -> Double {
        let start = clock.now
        change()
        draw()
        let time = clock.now - start
        try? await clock.sleep(until: start + .microseconds(16_667))
        return Self.milliseconds(time)
    }

    static func report(_ title: String, _ times: [Double], _ note: String = "") {
        let sorted = times.sorted()
        guard let longest = sorted.last else { return }
        func part(_ share: Double) -> Double { sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))] }
        let late = times.count { $0 > 16.7 }, late120 = times.count { $0 > 8.3 }
        print(String(format: "%@: %d steps, median %.1f ms, 99th percentile %.1f ms, longest %.1f ms, over 8.3 ms: %d, over 16.7 ms: %d%@",
                     title, times.count, part(0.5), part(0.99), longest, late120, late, note))
    }

    /// The same places in every run.
    struct Places {
        private var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        mutating func next() -> Double {
            seed &+= 0x9E37_79B9_7F4A_7C15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return Double(z >> 11) / Double(1 << 53)
        }
    }

    // MARK: The stack

    func steady(_ title: String, _ stack: FileStack, from start: CGFloat, speed: Double, seconds: Double) async {
        stack.scroll(to: start)
        draw()
        try? await Task.sleep(for: .milliseconds(600))
        var times: [Double] = [], y = start, empty = 0, worst: CGFloat = 0
        for _ in 0..<Int(seconds * 60) {
            y += speed / 60
            times.append(await step { stack.scroll(to: y) })
            if stack.emptyHeight > 0 { empty += 1; worst = max(worst, stack.emptyHeight) }
        }
        Self.report("\(title), \(Int(speed)) points a second", times, empty > 0 ? ", with empty files in \(empty) steps, \(Int(worst)) points at most" : ", never empty")
    }

    func run(_ stack: FileStack, loaded: Duration, first: Duration) async {
        let files = stack.entries.count
        let rows = stack.entries.reduce(0) { $0 + $1.file.rows }
        print("\(files) files, \(rows) rows, \(Int(stack.height)) points tall, \(stack.entries.count { !$0.isOpen }) files folded at first")
        print(String(format: "First files drawn after %.0f ms, all of them after %.0f ms", Self.milliseconds(first), Self.milliseconds(loaded)))
        print("Memory: \(Self.footprint()) MB")

        await steady("Scrolling", stack, from: 0, speed: 6000, seconds: 5)
        await steady("Scrolling fast", stack, from: stack.height * 0.3, speed: 40_000, seconds: 5)
        await steady("Scrolling very fast", stack, from: stack.height * 0.6, speed: 200_000, seconds: 3)

        var places = Places(), jumps: [Double] = [], waits: [Double] = []
        for _ in 0..<60 {
            let y = places.next() * stack.height
            let start = clock.now
            stack.scroll(to: y)
            draw()
            jumps.append(Self.milliseconds(clock.now - start))
            // What the first frame after a jump is missing, and until when.
            if stack.emptyHeight > 0 {
                while stack.emptyHeight > 0, clock.now - start < .seconds(3) { try? await Task.sleep(for: .milliseconds(1)) }
                waits.append(Self.milliseconds(clock.now - start))
            }
            draw()
            try? await Task.sleep(for: .milliseconds(60))
        }
        Self.report("Jumping", jumps)
        print("Jumps whose first frame had an empty file: \(waits.count) of \(jumps.count)" + (waits.max().map { String(format: ", filled after %.0f ms at most", $0) } ?? ""))

        // Folding what's at the top of the view, and opening it again.
        var folds: [Double] = [], opens: [Double] = []
        for _ in 0..<30 {
            var index = Int(places.next() * Double(files - 1))
            while !stack.entries[index].isOpen { index = (index + 1) % files }
            stack.scroll(to: stack.top(of: index))
            draw()
            try? await Task.sleep(for: .milliseconds(60))
            folds.append(await step { stack.setStaged(true, at: index) })
            opens.append(await step { stack.setStaged(false, at: index) })
        }
        Self.report("Checking a file, which folds it", folds)
        Self.report("Taking the check off, which opens it", opens)
        print(String(format: "Folding every file: %.1f ms", await step { stack.setAllOpen(false) }))
        print(String(format: "Opening every file: %.1f ms", await step { stack.setAllOpen(true) }))

        // The longest file, open, from inside it.
        guard let longest = stack.entries.indices.max(by: { stack.entries[$0].file.rows < stack.entries[$1].file.rows }) else { return }
        print("The longest file is \(stack.entries[longest].file.path), with \(stack.entries[longest].file.rows) rows")
        let start = clock.now
        stack.scroll(to: stack.top(of: longest))
        draw()
        let jump = Self.milliseconds(clock.now - start)
        while stack.emptyHeight > 0 { try? await Task.sleep(for: .milliseconds(1)) }
        print(String(format: "Jumping to it: %.1f ms, and its text showed after %.0f ms", jump, Self.milliseconds(clock.now - start)))
        await steady("Scrolling inside it", stack, from: stack.top(of: longest) + 3000, speed: 6000, seconds: 5)
        // Folding it from the middle, which its held row at the top lets you do.
        print(String(format: "Folding it from inside it: %.1f ms, opening it again: %.1f ms",
                     await step { stack.setOpen(false, at: longest) }, await step { stack.setOpen(true, at: longest) }))
        print("Diff views made: \(stack.bodiesMade)")
        print("Memory: \(Self.footprint()) MB")
    }

    // MARK: Checks

    func save(_ path: String) {
        guard let view = window.contentView?.superview ?? window.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("Saved \(path)")
    }

    /// Scrolls down and then sideways over the middle of a file's text, and says
    /// where that went. The ones going down are in this app's own queue, so they
    /// go through `WheelRouter` as real ones do. An event made here has no place
    /// in the window, so the ones going sideways go right to the view there.
    func wheel(_ stack: FileStack) async {
        stack.scroll(to: 0)
        draw()
        func scroll(_ dx: Int32, _ dy: Int32) -> NSEvent? {
            let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0)
            // The window it's for.
            event?.setIntegerValueField(CGEventField(rawValue: 51)!, value: Int64(window.windowNumber))
            return event.flatMap(NSEvent.init(cgEvent:))
        }
        func place() -> String { "stack at \(Int(stack.scrollView.contentView.bounds.minY)), each file's text sideways at \(stack.sidewaysInView.map { Int($0) })" }
        print("Before: \(place())")
        for _ in 0..<10 {
            if let event = scroll(0, -55) { NSApp.postEvent(event, atStart: false) }
            try? await Task.sleep(for: .milliseconds(20))
        }
        try? await Task.sleep(for: .milliseconds(300))
        print("After scrolling down over the text: \(place())")
        let frame = window.contentView?.superview
        let under = frame?.hitTest(NSPoint(x: window.frame.width / 2, y: window.frame.height / 2))
        for _ in 0..<10 {
            if let event = scroll(-30, 0) { under?.scrollWheel(with: event) }
            try? await Task.sleep(for: .milliseconds(20))
        }
        try? await Task.sleep(for: .milliseconds(300))
        print("After scrolling sideways over \(under.map { "\(type(of: $0))" } ?? "nothing"): \(place())")
    }

    // MARK: Today's view, for comparing

    func run(_ controller: DiffTextController, patch: FilePatch, title: String) async {
        var start = clock.now
        let document = await DiffTextBuilder.document(for: patch)
        print(String(format: "%@: %d rows, text built in %.0f ms", title, document.rowCount, Self.milliseconds(clock.now - start)))
        start = clock.now
        controller.show(document)
        draw()
        print(String(format: "Showing it: %.1f ms", Self.milliseconds(clock.now - start)))
        print("Memory: \(Self.footprint()) MB")
        let clip = controller.scrollView.contentView
        func bottom() -> CGFloat { max(0, (controller.scrollView.documentView?.frame.height ?? 0) - clip.bounds.height) }
        func move(_ y: CGFloat) {
            clip.scroll(to: NSPoint(x: 0, y: min(y, bottom())))
            controller.scrollView.reflectScrolledClipView(clip)
        }
        for speed in [6000.0, 40_000] {
            var times: [Double] = [], y = 3000.0
            move(y); draw()
            try? await Task.sleep(for: .milliseconds(600))
            for _ in 0..<300 {
                y += speed / 60
                if y > bottom() { y = 3000 }
                times.append(await step { move(y) })
            }
            Self.report("Scrolling, \(Int(speed)) points a second", times)
        }
        var places = Places(), jumps: [Double] = []
        for _ in 0..<60 {
            let y = places.next() * bottom()
            jumps.append(await step { move(y) })
            try? await Task.sleep(for: .milliseconds(60))
        }
        Self.report("Jumping", jumps)
        print("Memory: \(Self.footprint()) MB")
    }
}
