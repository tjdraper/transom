#if os(macOS)
import AppKit
import TransomKit
import UniformTypeIdentifiers

/// Opens a project's file in the app that macOS has for it.
///
/// Nothing a project carries runs before it's trusted, so a file that opening would run is only shown in Finder.
struct OpeningElsewhere {
    enum Way: Equatable {
        case app(URL)
        case finder
        /// It's on another computer, and can't be opened from here.
        case none
    }

    // What macOS runs, or follows to something else, when it opens it.
    private static let running: [UTType] = [
        .executable, .application, .applicationExtension, .bundle, .script, .internetLocation, .symbolicLink,
        .aliasFile,
    ] + ["com.apple.terminal.settings", "com.apple.terminal.session", "com.apple.automator-workflow"]
        .compactMap { UTType($0) }

    private static let runningApps: Set<String> = ["com.apple.Terminal", "com.apple.installer"]

    private let path: String
    private let workspace: Workspace

    init(of path: String, in workspace: Workspace) {
        self.path = path
        self.workspace = workspace
    }

    private var isHere: Bool {
        workspace.runner.isThisMac
    }

    var way: Way {
        let url = URL(filePath: path)
        guard isHere else {
            let type = UTType(filenameExtension: url.pathExtension)
            let app = type.flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) }
            return Self.way(type: type, app: app, isHere: false)
        }
        let type = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
        return Self.way(type: type, app: NSWorkspace.shared.urlForApplication(toOpen: url), isHere: true)
    }

    static func way(type: UTType?, app: URL?, isHere: Bool) -> Way {
        let other = isHere ? Way.finder : .none
        guard let type, let app, !running.contains(where: type.conforms(to:)) else {
            return other
        }
        let id = Bundle(url: app)?.bundleIdentifier
        return id.map(runningApps.contains) == false ? .app(app) : other
    }

    /// What the button for it says, or nil when there's nothing to do.
    var title: String? {
        switch way {
        case let .app(app):
            // Finder can be set to show every name's extension.
            let shown = FileManager.default.displayName(atPath: app.path(percentEncoded: false))
            let name = shown.hasSuffix(".app") ? String(shown.dropLast(4)) : shown
            return isHere ? String(localized: "Open in \(name)") : String(localized: "Open a Copy in \(name)")
        case .finder:
            return String(localized: "Show in Finder")
        case .none:
            return nil
        }
    }

    /// Why the file isn't shown here.
    var explanation: String {
        let name = path.lastPathComponent
        if case .app = way, !isHere {
            return String(localized: """
            “\(name)” isn’t text, an image, or a PDF. It’s on \(workspace.runner.name), so another app gets a copy \
            that can’t be changed.
            """)
        }
        return String(localized: "“\(name)” isn’t text, an image, or a PDF.")
    }

    func open(over window: NSWindow?) {
        switch way {
        case let .app(app) where isHere: open(URL(filePath: path), in: app, over: window)
        case let .app(app): openCopy(in: app, over: window)
        case .finder: NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
        case .none: NSSound.beep()
        }
    }

    private func open(_ url: URL, in app: URL, over window: NSWindow?) {
        Task {
            do {
                try await NSWorkspace.shared.open(
                    [url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()
                )
            } catch {
                fail(error, over: window)
            }
        }
    }

    private func fail(_ error: any Error, over window: NSWindow?) {
        let title = String(localized: "“\(path.lastPathComponent)” couldn’t be opened")
        FailureAlert.show(title, error, on: workspace.runner, over: window)
    }

    private func openCopy(in app: URL, over window: NSWindow?) {
        Task {
            let folder = FileManager.default.temporaryDirectory.appending(path: "Opened-\(UUID().uuidString)")
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                fail(error, over: window)
                return
            }
            let request = CopyRequest(
                source: path, folder: folder.path(percentEncoded: false), name: path.lastPathComponent
            )
            let outcome = await workspace.copies.copy(
                [request], from: .runner(workspace.runner), to: .thisMac, over: window
            )
            guard let placed = outcome.placed.first else {
                return
            }
            do {
                let copy = URL(filePath: placed)
                try Self.protect(copy)
                open(copy, in: app, over: window)
            } catch {
                fail(error, over: window)
            }
        }
    }

    /// Marks a copy as from elsewhere, so macOS checks it as it does a download, and locks it, since what's changed
    /// in it would never get back to the project.
    static func protect(_ copy: URL) throws {
        var copy = copy
        var values = URLResourceValues()
        values.quarantineProperties = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
            kLSQuarantineAgentNameKey as String: "Transom",
        ]
        try copy.setResourceValues(values)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o400], ofItemAtPath: copy.path(percentEncoded: false)
        )
    }
}
#endif
