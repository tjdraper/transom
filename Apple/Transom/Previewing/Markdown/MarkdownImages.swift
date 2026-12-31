#if os(macOS)
import AppKit
import TransomCore
import TransomKit

/// The images of one Markdown preview. Those in the project are read by its runner. One on the internet is only
/// loaded once someone asks for it, since loading it tells its server who's reading.
final class MarkdownImages {
    private enum Source: Hashable {
        case file(String)
        case web(URL)
        case none
    }

    /// The most that one image can be, in bytes, and four times that in pixels.
    private static let most = 100_000_000

    /// Called with an image that changed, which its attachments then show.
    var onChange: ((MarkdownImageAttachment) -> Void)?
    private let workspace: Workspace
    private let path: () -> String
    private var states: [Source: MarkdownImageAttachment.State] = [:]
    private var revisions: [String: String] = [:]
    private let attachments = NSHashTable<MarkdownImageAttachment>.weakObjects()
    private var loading: [Source: Task<Void, Never>] = [:]
    /// While addresses are being typed, one is only read or loaded once the typing pauses. Otherwise, a server that's
    /// always allowed would be asked for every part of one.
    var isBeingTyped = false
    var isDark = false {
        didSet {
            if isDark != oldValue {
                attachments.allObjects.forEach(show)
            }
        }
    }

    init(in workspace: Workspace, ofFile path: @escaping () -> String) {
        self.workspace = workspace
        self.path = path
    }

    isolated deinit {
        loading.values.forEach { $0.cancel() }
    }

    func add(_ attachment: MarkdownImageAttachment) {
        attachments.add(attachment)
        show(attachment)
    }

    /// Reads the project's images again, when their files changed.
    func refresh() {
        for case let .file(path) in Array(states.keys) {
            read(path)
        }
    }

    /// Loads one from the internet, now that someone asked for it.
    func load(_ address: String) {
        if case let .web(url) = source(address) {
            load(url, isAsked: true)
        }
    }

    /// Loads those that are waiting for a click, and don't need one any more.
    func loadAllowed() {
        for case let (.web(url), .notAsked(host)) in states where domains.allows(host) && isAllowed(url) {
            load(url, isAsked: false)
        }
    }

    private var domains: ImageDomains {
        Settings.shared.display.preview.imageDomains
    }

    private func isAllowed(_ url: URL) -> Bool {
        url.host().map(domains.allows) == true
    }

    /// The servers that the images are on, which someone can always load from.
    var hosts: [String] {
        Set(attachments.allObjects.compactMap(host)).sorted()
    }

    func host(of attachment: MarkdownImageAttachment) -> String? {
        guard case let .web(url) = source(address(of: attachment)) else {
            return nil
        }
        // An image can turn out to be on another server, which is then the one that's asked about.
        if case let .notAsked(host) = attachment.state {
            return host.isEmpty ? nil : host
        }
        return url.host()?.lowercased()
    }

    /// One that nobody asked for only goes to servers that are always allowed, wherever the first one sends it.
    private func load(_ url: URL, isAsked: Bool) {
        switch states[.web(url)] {
        case .loading, .shown: return
        default: break
        }
        change(.web(url), to: .loading)
        let allowed = isAsked ? nil : domains, isWaiting = isBeingTyped && !isAsked
        loading[.web(url)] = Task { [weak self] in
            if isWaiting, await self?.isStillWanted(.web(url)) != true {
                return
            }
            let state = await WebImage.state(from: url, atMost: Self.most, onlyFrom: allowed)
            if !Task.isCancelled {
                self?.change(.web(url), to: state)
            }
        }
    }

    /// The address that a click on it loads, for one that isn't loaded.
    func unloadedAddress(of attachment: MarkdownImageAttachment) -> String? {
        switch attachment.state {
        case .notAsked: return address(of: attachment)
        case .failed:
            if case .web = source(address(of: attachment)) {
                return address(of: attachment)
            }
            return nil
        default: return nil
        }
    }

    private func address(of attachment: MarkdownImageAttachment) -> String {
        isDark && !attachment.darkAddress.isEmpty ? attachment.darkAddress : attachment.address
    }

    private func source(_ address: String) -> Source {
        let root = workspace.openProject?.project.path
        switch MarkdownLink(address, inFile: path(), root: root) {
        case let .file(path, _): return .file(path)
        case let .elsewhere(url) where url.scheme != "mailto": return .web(url)
        default: return .none
        }
    }

    private func show(_ attachment: MarkdownImageAttachment) {
        let source = source(address(of: attachment))
        if let state = states[source] {
            attachment.change(to: state)
            onChange?(attachment)
            return
        }
        switch source {
        case let .file(path):
            states[source] = .waiting
            read(path)
        case let .web(url):
            states[source] = .notAsked(url.host() ?? "")
        case .none:
            states[source] = .failed(String(localized: "not in this project"))
        }
        attachment.change(to: states[source] ?? .waiting)
        onChange?(attachment)
        if case let .web(url) = source, isAllowed(url) {
            load(url, isAsked: false)
        }
    }

    /// Whether an image still has this address once the typing has paused. One that doesn't is forgotten.
    private func isStillWanted(_ source: Source) async -> Bool {
        try? await Task.sleep(for: .milliseconds(500))
        guard !Task.isCancelled else {
            return false
        }
        let isWanted = attachments.allObjects.contains { self.source(address(of: $0)) == source }
        if !isWanted {
            states[source] = nil
            loading[source] = nil
        }
        return isWanted
    }

    private func change(_ source: Source, to state: MarkdownImageAttachment.State) {
        states[source] = state
        loading[source] = nil
        for attachment in attachments.allObjects where self.source(address(of: attachment)) == source {
            attachment.change(to: state)
            onChange?(attachment)
        }
    }

    // MARK: From the project

    private func read(_ path: String) {
        let source = Source.file(path)
        guard loading[source] == nil else {
            return
        }
        let isWaiting = isBeingTyped && revisions[path] == nil
        loading[source] = Task { [weak self, client = workspace.runner.client, known = revisions[path]] in
            if isWaiting, await self?.isStillWanted(source) != true {
                return
            }
            var state: MarkdownImageAttachment.State?
            var revision: String?
            do {
                let found = try await FileReading(path: path, most: Self.most)
                    .read(unlessAt: known, from: client) { _ in
                        // The box says that it's loading, and not how much has come.
                    }
                revision = found?.revision
                if let found {
                    state = await ProjectImage.state(of: found, atMost: Self.most)
                }
            } catch {
                state = .failed(String(localized: "not found"))
            }
            guard !Task.isCancelled, let self else {
                return
            }
            loading[source] = nil
            // What's here stays when it can't be read again, as without a connection.
            if case .failed = state, case .shown = states[source] {
                return
            }
            if let revision {
                revisions[path] = revision
            }
            if let state {
                change(source, to: state)
            }
        }
    }
}
#endif
