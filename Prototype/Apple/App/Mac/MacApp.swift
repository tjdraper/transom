#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore

@main
enum MacApp {
    static func main() {
        let delegate = MacAppDelegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.mainMenu = MacMenu.make()
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }
}

final class MacAppDelegate: NSObject, NSApplicationDelegate {
    private var windows: [NSWindow] = []
    private var benchmark: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = LaunchOptions(arguments: CommandLine.arguments)
        if let folder = options.benchmarkFolder {
            benchmark = Task {
                await MacBenchmark(folder: folder, output: options.output, usesTextKit: options.usesTextKit).run()
                NSApplication.shared.terminate(nil)
            }
            return
        }
        if options.checksInput {
            exit(MacInputCheck().run() ? 0 : 1)
        }
        for path in options.files {
            show(path)
        }
        if windows.isEmpty {
            openDocument(nil)
        }
        NSApplication.shared.activate()
        if options.measuresLaunch {
            CATransaction.flush()
            print("Launched to a drawn window in \(Int(processAge())) ms")
            exit(0)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            show(url.path)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { benchmark == nil }

    @objc func openDocument(_ sender: Any?) {
        let panel = NSOpenPanel()
        if panel.runModal() == .OK, let url = panel.url {
            show(url.path)
        }
    }

    /// Measures with the samples in a folder the user picks, which also gives the app leave to read them.
    @objc func measure(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose the Samples folder. Measuring takes about a minute, and types and scrolls by itself."
        panel.prompt = "Measure"
        guard benchmark == nil, panel.runModal() == .OK, let folder = panel.url else { return }
        benchmark = Task {
            let measuring = MacBenchmark(folder: folder.path, output: nil, usesTextKit: false)
            await measuring.run()
            benchmark = nil
            let model = EditorModel()
            model.document.setText(std.string(Self.report(measuring)), .PlainText)
            show(model, title: "Results: select all and copy to share them")
        }
    }

    private static func report(_ benchmark: MacBenchmark) -> String {
        let screen = MacBenchmark.screen ?? NSScreen.main
        let rate = screen?.maximumFramesPerSecond ?? 0
        let system = ProcessInfo.processInfo.operatingSystemVersionString
        return "Measured on a display of up to \(rate) Hz, scale \(screen?.backingScaleFactor ?? 0), macOS \(system)\n"
            + benchmark.frameRates + "Each line is median / 99th percentile / worst.\n\n" + benchmark.results.map(\.summary).joined(separator: "\n")
    }

    private func show(_ path: String) {
        let model = EditorModel()
        guard model.open(path: path) else { return }
        show(model, title: (path as NSString).lastPathComponent)
    }

    private func show(_ model: EditorModel, title: String) {
        let window = Self.makeWindow(title: title)
        let editor = MacEditorView(model: model)
        window.contentView = editor
        window.makeFirstResponder(editor.canvas)
        window.center()
        window.makeKeyAndOrderFront(nil)
        windows.append(window)
    }

    static func makeWindow(title: String) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1200, height: 900),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        return window
    }
}

enum MacMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        add(to: main, "Transom Prototype", [
            NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "q")
        ])
        add(to: main, "File", [
            NSMenuItem(title: "Open…", action: #selector(MacAppDelegate.openDocument), keyEquivalent: "o"),
            NSMenuItem(title: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w"),
        ])
        let redo = NSMenuItem(title: "Redo", action: #selector(MacTextCanvas.redo), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        add(to: main, "Edit", [
            NSMenuItem(title: "Undo", action: #selector(MacTextCanvas.undo), keyEquivalent: "z"),
            redo,
            .separator(),
            NSMenuItem(title: "Cut", action: #selector(MacTextCanvas.cut), keyEquivalent: "x"),
            NSMenuItem(title: "Copy", action: #selector(MacTextCanvas.copy(_:)), keyEquivalent: "c"),
            NSMenuItem(title: "Paste", action: #selector(MacTextCanvas.paste), keyEquivalent: "v"),
            NSMenuItem(title: "Select All", action: #selector(NSResponder.selectAll), keyEquivalent: "a"),
        ])
        add(to: main, "View", [
            NSMenuItem(title: "Wrap Lines", action: #selector(MacTextCanvas.toggleWrapping), keyEquivalent: "l"),
            NSMenuItem(title: "Fold", action: #selector(MacTextCanvas.toggleFold), keyEquivalent: "-"),
            .separator(),
            NSMenuItem(title: "Measure…", action: #selector(MacAppDelegate.measure), keyEquivalent: ""),
        ])
        return main
    }

    private static func add(to main: NSMenu, _ title: String, _ items: [NSMenuItem]) {
        let menu = NSMenu(title: title)
        menu.items = items
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = menu
        main.addItem(item)
    }
}
#endif
