import AppKit
import Network
import Synchronization
import Testing
@testable import Transom
import TransomKit

/// The images of a preview, for a runner that can't be reached.
@MainActor
struct MarkdownImagesTests {
    private let pane = MarkdownPane()
    private let images: MarkdownImages

    init() {
        let client = RunnerClient(
            client: ClientInfo(kind: "app", version: "1", platform: "macOS"), identity: nil,
            keptEdits: FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)"),
            retrying: .whenTold
        ) { throw CancellationError() }
        let runner = Runner(id: "test", name: "Test", paired: nil, client: client)
        let project = OpenProject(Project(id: "p_1", path: "/shop", name: "shop"), on: runner)
        images = MarkdownImages(in: project) { "/shop/docs/README.md" }
        pane.frame = NSRect(x: 0, y: 0, width: 600, height: 500)
        images.onChange = { [pane, unowned images] in
            _ = pane.textView.show($0, loading: images.unloadedAddress(of: $0))
        }
    }

    /// Shows a file, and returns its images.
    private func show(_ markdown: String) async -> [MarkdownImageAttachment] {
        let update = await MarkdownReading.read(.init(
            text: DocumentText(markdown), look: MarkdownLook(for: pane, tabColumns: 4), toggled: [], shown: nil,
            isAllNew: false
        ))
        let text = NSMutableAttributedString()
        update.parts.forEach { text.append($0.text) }
        pane.textView.textStorage?.setAttributedString(text)
        var found: [MarkdownImageAttachment] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            (value as? MarkdownImageAttachment).map { found.append($0) }
        }
        found.forEach(images.add)
        return found
    }

    private var targets: [MarkdownTarget.Kind?] {
        guard let text = pane.textView.textStorage else {
            return []
        }
        var found: [MarkdownTarget.Kind?] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if value is MarkdownImageAttachment {
                found.append((text.attribute(.link, at: range.location, effectiveRange: nil) as? MarkdownTarget)?.kind)
            }
        }
        return found
    }

    @Test func nothingIsLoadedFromTheInternetUntilSomeoneAsks() async throws {
        // Arrange
        let connections = Mutex(0)
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            connections.withLock { $0 += 1 }
            connection.cancel()
        }
        await withCheckedContinuation { ready in
            listener.stateUpdateHandler = { state in
                if case .ready = state {
                    ready.resume()
                }
            }
            listener.start(queue: .global())
        }
        defer { listener.cancel() }
        let address = "http://127.0.0.1:\(listener.port?.rawValue ?? 0)"

        // Act
        let found = await show("""
        ![a](\(address)/a.png) <img src="\(address)/b.png" srcset="\(address)/c.png 2x">

        <picture><source media="(prefers-color-scheme: dark)" srcset="\(address)/d.png">
        <img src="\(address)/e.png"></picture>

        <video src="\(address)/f.mp4"></video> <link rel="stylesheet" href="\(address)/g.css"> ![](//127.0.0.1/h.png)
        """)
        images.refresh()
        try await Task.sleep(for: .milliseconds(300))

        // Assert
        #expect(found.count == 4)
        for image in found {
            guard case .notAsked("127.0.0.1") = image.state else {
                Issue.record("\(image.address) is \(image.state)")
                continue
            }
        }
        #expect(connections.withLock { $0 } == 0)
    }

    @Test func aClickLoadsAnImageBeforeItsLinkIsFollowed() async {
        // Arrange
        let badge = "https://example.com/badge.svg"
        let found = await show("[![Build](\(badge))](https://ci.example.com) ![alone](\(badge))")
        #expect(targets == [.loadImage(badge), .loadImage(badge)])

        // Act
        for image in found {
            image.change(to: .shown(NSImage(size: NSSize(width: 80, height: 20)), NSSize(width: 80, height: 20)))
            images.onChange?(image)
        }

        // Assert
        #expect(targets == [.address("https://ci.example.com"), nil])
    }

    @Test func anImageOutsideOfTheProjectIsNotRead() async {
        let found = await show("![](../../secret.png) ![](file:///etc/x.png) ![](data:image/png;base64,AA==)")
        #expect(found.count == 3)
        for image in found {
            guard case .failed = image.state else {
                Issue.record("\(image.address) is \(image.state)")
                continue
            }
        }
    }
}
