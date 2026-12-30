#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// When opening a file asks first, and when this Mac hasn't the memory for it. Its runner says the same of its
/// own computer.
enum LargeFiles {
    static let askedOver = 250_000_000

    /// The largest file this Mac can open, given how much text it has open already. A quarter of its memory,
    /// within limits, is left for everything else.
    static func most(withOpen open: Int, memory: Int = Int(ProcessInfo.processInfo.physicalMemory)) -> Int {
        let left = min(max(memory / 4, 512 << 20), 4 << 30)
        // What a text needs besides its own bytes is about a tenth of them. A small file is never refused.
        return max(1 << 20, max(memory / 4, memory - left) / 11 * 10 - open)
    }

    static func text(for size: Int) -> String {
        size.formatted(.byteCount(style: .file))
    }

    /// Asks whether to open a file of a size.
    static func ask(_ name: String, size: Int, over window: NSWindow, then open: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = String(localized: "“\(name)” is \(text(for: size)). Do you want to open it?")
        alert.informativeText = String(localized: "It takes at least that much memory for as long as it’s open.")
        alert.addButton(withTitle: String(localized: "Open"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        alert.beginSheetModal(for: window) { open($0 == .alertFirstButtonReturn) }
    }
}

/// Why a file couldn't be opened, and whether trying again could help.
struct OpeningRefusal: Equatable {
    /// How large the file is, when a person has to say whether to open it.
    var askedSize: Int?
    var text: String
    var canTryAgain = true

    /// `most` is what this Mac can open.
    init(_ error: RunnerError, of name: String, on runner: String, isThisMac: Bool, most: Int) {
        guard error.code == .unreadable, let size = error.data?.number("size") else {
            text = FailureText.text(for: error)
            return
        }
        if error.data?["reason"] == "tooLarge" {
            let largest = LargeFiles.text(for: error.data?.number("largest") ?? 0)
            text = isThisMac ? Self.tooLarge(name, size, largest) : String(localized: """
            “\(name)” is \(LargeFiles.text(for: size)). \(runner) can open at most \(largest) now, and leave \
            enough memory for everything else.
            """)
            canTryAgain = false
        } else if size > most {
            text = Self.tooLarge(name, size, LargeFiles.text(for: most))
            canTryAgain = false
        } else {
            text = ""
            askedSize = size
            canTryAgain = false
        }
    }

    private static func tooLarge(_ name: String, _ size: Int, _ largest: String) -> String {
        String(localized: """
        “\(name)” is \(LargeFiles.text(for: size)). This Mac can open at most \(largest) now, and leave enough \
        memory for everything else.
        """)
    }
}

/// Opening a file that may be large, or can't be opened.
extension OpenFile {
    func tryAgain() {
        if let picture {
            picture.load()
        } else {
            openAgain()
        }
    }

    func openAgain() {
        if let link {
            started = .now
            let most = LargeFiles.most(withOpen: runner.files.size)
            Task { [client = runner.client] in await client.openAgain(link, largest: most) }
        }
    }

    /// Gives up on opening it, and closes its tabs.
    func stopOpening() {
        if let picture, picture.isShown {
            // Only what changed in it since is on its way.
            picture.stop()
            tellTabs()
            return
        }
        for tab in tabs {
            tab.part?.area?.close(tab)
        }
    }

    /// Has the lines that someone is looking at arrive before the others.
    func want(_ line: transom.LineIndex?) {
        if !isReady, let line {
            link?.want(line: line.value)
        }
    }

    func tellTabs() {
        for tab in tabs {
            tab.statusChanged()
        }
    }

    private func showPicture() {
        if picture == nil {
            picture = Picture(path: path, on: runner) { [weak self] in
                self?.tellTabs()
            }
        }
        picture?.load()
    }

    /// Asks, or says why it can't be opened.
    func takeRefusal() {
        guard !hasText, let error = status.refusal else {
            refusal = nil
            return
        }
        if error.code == .notText {
            showPicture()
            return
        }
        if error.code == .notFound {
            runner.isGone(path)
        }
        let most = LargeFiles.most(withOpen: runner.files.size)
        let new = OpeningRefusal(
            error, of: path.lastPathComponent, on: runner.name, isThisMac: runner.isThisMac, most: most
        )
        let isAskedAlready = refusal == new
        refusal = new
        if let size = new.askedSize, !isAskedAlready, let window = tabs.first(where: \.isInFront)?.window {
            LargeFiles.ask(path.lastPathComponent, size: size, over: window) { [weak self] isWanted in
                if isWanted {
                    self?.openAgain()
                } else {
                    self?.stopOpening()
                }
            }
        }
    }
}
#endif
