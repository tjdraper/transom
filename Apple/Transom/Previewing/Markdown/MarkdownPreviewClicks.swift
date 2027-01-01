#if os(macOS)
import AppKit
import CxxStdlib
import TransomCore
import TransomKit

/// What clicks do, and links that go to somewhere else in the file.
extension MarkdownFilePreview {
    func changed(_ attachment: MarkdownImageAttachment) {
        if markdown.textView.show(attachment, loading: images.unloadedAddress(of: attachment)) {
            following.refollow()
        }
    }

    var imageHosts: [String] {
        images.hosts
    }

    // MARK: Clicks

    /// What the addresses of what refers to a footnote start with.
    private static let wayBack = "#fnref-"

    func goToCode(at place: Int) {
        if let source = parts.source(at: place, in: markdown.textView.string as NSString) {
            following.goToCode(at: source)
        }
    }

    func click(_ target: MarkdownTarget, at place: Int) {
        switch target.kind {
        case let .loadImage(address): images.load(address)
        case let .details(index): toggle(index, at: place)
        case let .task(box): check(box, at: place)
        case let .address(address) where editing != nil && address.hasPrefix(Self.wayBack):
            go(to: String(address.dropFirst()), isAtTop: false)
        case .address where editing != nil && !NSEvent.modifierFlags.contains(.command):
            markdown.textView.setSelectedRange(NSRange(location: place, length: 0))
        case let .address(address): open(address)
        }
    }

    private func check(_ box: Int, at place: Int) {
        editing?.settle()
        if let index = parts.part(at: place) {
            editing?.change { _ = $0.toggleTask(.init(value: Int64(box + parts.sources[index]))) }
        }
    }

    private func toggle(_ details: Int, at place: Int) {
        guard let index = parts.part(at: place), let shown else {
            return
        }
        parts.toggle(details, inPart: index)
        let part = MarkdownBuilder.part(
            Int32(index), of: shown.preview, look: look, toggled: parts.toggled[index],
            cursors: editing?.ends ?? []
        )
        replace(index ..< index + 1, with: [part], sources: parts.sources)
        if let readText {
            following.take(parts.blocksInOrder, of: readText)
        }
    }

    private func open(_ address: String) {
        guard let tab else {
            return
        }
        switch MarkdownLink(address, inFile: file.path, root: tab.workspace.openProject?.project.path) {
        case let .here(name):
            go(to: name)
        case let .file(path, name):
            tab.part?.becomeActive()
            tab.part?.area?.open(path, showing: name)
        case let .elsewhere(url):
            NSWorkspace.shared.open(url)
        case .refused:
            FailureAlert.show(
                String(localized: "This link can’t be opened from here"),
                String(localized: """
                It isn’t to a web page, an email address, or a file in this project: \(address)
                """),
                over: window
            )
        }
    }

    /// Goes to a heading, or to something else that has a name.
    func go(to name: String, isAtTop: Bool = true) {
        guard let shown else {
            waitingName = name
            return
        }
        guard !name.isEmpty else {
            markdown.scroll(to: 0)
            following.previewScrolled()
            return
        }
        let block = shown.preview.blockNamed(std.string(name))
        let index = (0 ..< shown.preview.partCount()).last { shown.preview.part($0).block <= block }
        guard block >= 0, let index,
              let place = parts.place(ofBlock: Int(block - shown.preview.part(index).block), inPart: Int(index)) else {
            NSSound.beep()
            return
        }
        markdown.reveal(place, isAtTop: isAtTop)
        following.previewScrolled()
    }
}
#endif
