import AppKit
import DiffUI
import GitCore
import QuartzCore

let usage = """
    one-scroll --repo <path> --from <revision> --to <revision> [options]

      --bench            Measure it and quit, rather than leaving the window open.
      --view <name>      stack: every file in one scroll (the default).
                         one-file: the longest file alone, in the view Roga has today.
                         one-text: every file in one text, in that same view.
      --shots <folder>   Save pictures of the window, check where scrolls go, and quit.
      --fold-over <n>    Files with more changed lines start folded. 0 folds none. 500 if not given.
      --at-once <n>      Files with up to this many rows are built as they come into view. 200 if not given.
    """

var options: [String: String] = [:]
var isBenchmark = false
var arguments = CommandLine.arguments.dropFirst()
while let argument = arguments.popFirst() {
    if argument == "--bench" { isBenchmark = true; continue }
    guard argument.hasPrefix("--"), let value = arguments.popFirst() else { print(usage); exit(2) }
    options[String(argument.dropFirst(2))] = value
}
guard let repository = options["repo"], let from = options["from"], let to = options["to"] else { print(usage); exit(2) }
setlinebuf(stdout)

let app = NSApplication.shared
// A benchmark doesn't take the keyboard from whatever else is going on.
app.setActivationPolicy(isBenchmark ? .accessory : .regular)
let window = NSWindow(
    contentRect: NSRect(x: 80, y: 80, width: 800, height: 840),
    styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false
)
window.title = "One scroll · \(from)..\(to)"
window.isReleasedWhenClosed = false

/// Sends a scroll that's mostly up or down to the stack, wherever the pointer is.
/// Each file's own scroll view keeps the ones that go sideways.
final class WheelRouter {
    private var isSideways = false
    private var monitor: Any?

    init(_ stack: FileStack) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak stack] event in
            guard let self, let stack, event.window === stack.scrollView.window else { return event }
            if event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty) {
                isSideways = abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY)
            }
            if isSideways { return event }
            stack.scrollView.scrollWheel(with: event)
            return nil
        }
    }
}

final class Keys: NSObject, NSApplicationDelegate {
    let stack: FileStack
    init(_ stack: FileStack) { self.stack = stack }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    func makeMenu() -> NSMenu {
        let bar = NSMenu()
        func add(_ title: String, _ items: [(String, Selector, String)]) {
            let menu = NSMenu(title: title)
            for (name, action, key) in items { menu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            for item in menu.items where responds(to: item.action) { item.target = self }
            let top = NSMenuItem()
            top.submenu = menu
            bar.addItem(top)
        }
        add("One scroll", [("Quit", #selector(NSApplication.terminate), "q")])
        add("Edit", [("Copy", #selector(NSText.copy(_:)), "c"), ("Select All", #selector(NSText.selectAll(_:)), "a")])
        add("View", [("Fold Every File", #selector(foldAll), "["), ("Open Every File", #selector(openAll), "]")])
        return bar
    }

    @objc func foldAll() { stack.setAllOpen(false) }
    @objc func openAll() { stack.setAllOpen(true) }
}

let stack = FileStack()
stack.foldOver = options["fold-over"].flatMap(Int.init) ?? 500
stack.buildAtOnce = options["at-once"].flatMap(Int.init) ?? 200
let router = WheelRouter(stack)
let keys = Keys(stack)
app.delegate = keys
app.mainMenu = keys.makeMenu()

Task {
    do {
        let clock = ContinuousClock()
        let start = clock.now
        var first: Duration?
        let benchmark = Benchmark(window: window)
        let view = options["view"] ?? "stack"
        if view == "stack" { window.contentView = stack.scrollView }
        if isBenchmark { window.orderFrontRegardless() } else { window.makeKeyAndOrderFront(nil); app.activate() }
        window.displayIfNeeded()

        var files: [ChangedFile] = []
        var appends: [Double] = []
        for try await batch in Patches.load(repository: repository, from: from, to: to) {
            guard view == "stack" else { files += batch; continue }
            let began = clock.now
            stack.append(batch)
            if first == nil || isBenchmark { benchmark.draw() }
            appends.append(Benchmark.milliseconds(clock.now - began))
            if first == nil { first = clock.now - start }
        }
        let loaded = clock.now - start
        window.title += " · \(stack.entries.count.formatted()) files"
        if let path = options["shots"] {
            // The start, the middle of a file, and one that's been checked.
            let names = ["start", "inside", "checked"]
            for (index, name) in names.enumerated() {
                if index == 1 { stack.scroll(to: 1500) }
                if index == 2 { stack.scroll(to: 0); stack.setStaged(true, at: 0) }
                benchmark.draw()
                try await Task.sleep(for: .milliseconds(400))
                benchmark.save("\(path)/\(name).png")
            }
            await benchmark.wheel(stack)
            exit(0)
        }
        guard isBenchmark else { return }

        switch view {
        case "stack":
            Benchmark.report("Adding files as git prints them", appends)
            await benchmark.run(stack, loaded: loaded, first: first ?? loaded)
        case "one-file", "one-text":
            let controller = DiffTextController()
            controller.stageHunk = { _ in }
            controller.discardHunk = { _ in }
            window.contentView = controller.view
            let patch: FilePatch
            if view == "one-file" {
                patch = files.max { $0.rows < $1.rows }!.patch
            } else {
                var bytes: [UInt8] = [], lines: [FilePatch.Line] = []
                for file in files {
                    let offset = bytes.count
                    bytes += file.patch.bytes
                    lines += file.patch.lines.map { .init(kind: $0.kind, oldNumber: $0.oldNumber, newNumber: $0.newNumber, text: $0.text.lowerBound + offset..<$0.text.upperBound + offset) }
                }
                patch = FilePatch(bytes: bytes, lines: lines)
            }
            files = []
            await benchmark.run(controller, patch: patch, title: view)
        default:
            print(usage)
        }
        exit(0)
    } catch {
        print("Failed: \(error)")
        exit(1)
    }
}
app.run()
