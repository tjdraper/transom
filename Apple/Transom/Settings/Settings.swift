#if os(macOS)
import Foundation
import Observation

/// How the app looks and behaves, from the files in one folder (§9 of the plan).
///
/// What's read while the app runs is a copy on this device, which follows the folder. So the last settings go on
/// being used while the folder is gone, or has something in it that can't be read.
@Observable
final class Settings {
    static let shared = Settings(home: homeOnThisDevice)

    // The tests run inside the app, and never use the real one.
    private static var homeOnThisDevice: URL {
        let isTesting = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        return isTesting
            ? FileManager.default.temporaryDirectory.appending(path: "TransomTests-\(UUID().uuidString)")
            : URL.applicationSupportDirectory.appending(path: "Transom")
    }

    struct UnusableFolder: Error {
        var problem: SettingsFolder.Problem?
        /// The one that isn't valid JSON.
        var file: SettingsFile?
    }

    private let home: URL
    private(set) var display: DisplaySettings
    private(set) var shortcuts: ShortcutSettings
    /// What the folder said when it was last asked.
    private(set) var found = SettingsFolder.Found()
    private(set) var folder: SettingsFolder
    private var kept: KeptSettings
    @ObservationIgnored private let downloaded: AsyncStream<Void>.Continuation
    @ObservationIgnored private var downloading: Task<Void, Never>?
    @ObservationIgnored private var watcher: SettingsFolderWatcher?
    @ObservationIgnored private var synchronizing: Task<Void, Never>?
    @ObservationIgnored private var isDueAgain = false
    /// Both folders are copied to the same place, so only one of them can be read at a time.
    @ObservationIgnored private var isChoosing = false
    /// Called once `display` has changed.
    @ObservationIgnored var onDisplayChange: (() -> Void)?
    /// Called once `shortcuts` has changed.
    @ObservationIgnored var onShortcutsChange: (() -> Void)?
    /// Called once there are other themes or fonts.
    @ObservationIgnored var onFilesChange: (() -> Void)?

    init(home: URL) {
        self.home = home
        let kept = KeptSettings(home: home)
        self.kept = kept
        display = DisplaySettings(kept.now(.settings))
        shortcuts = ShortcutSettings(kept.now(.shortcuts))
        let (downloads, downloaded) = AsyncStream.makeStream(of: Void.self)
        self.downloaded = downloaded
        folder = Self.folder(at: kept.device.folder, home, kept.copy, downloaded)
        downloading = Task { [weak self] in
            for await _ in downloads {
                self?.synchronize()
            }
        }
        if folder.isShared {
            synchronize()
        } else {
            take(folder.synchronizeNow(kept.waiting))
        }
        watch()
    }

    isolated deinit {
        downloading?.cancel()
    }

    /// Without one that was chosen, it's a folder that's only on this device.
    private static func folder(
        at chosen: URL?, _ home: URL, _ copy: URL, _ downloaded: AsyncStream<Void>.Continuation
    ) -> SettingsFolder {
        let url = chosen ?? home.appending(path: "Settings", directoryHint: .isDirectory)
        return SettingsFolder(url: url, isShared: chosen != nil, copy: copy) { downloaded.yield() }
    }

    private func watch() {
        watcher = SettingsFolderWatcher(folder: folder.url) { [weak self] in
            self?.synchronize()
        }
    }

    /// Has the themes and fonts to use.
    var filesInUse: URL {
        kept.copy
    }

    // MARK: Changing them

    /// Changes how files look, now and after a relaunch. It throws when that can't be kept, and then it's only
    /// until the app quits.
    func changeDisplay(_ change: (inout DisplaySettings) -> Void) throws {
        let before = display
        change(&display)
        let changes = display.changes(since: before)
        guard !changes.isEmpty else {
            return
        }
        onDisplayChange?()
        try kept.change(changes, in: .settings)
        synchronize()
    }

    /// Gives commands other shortcuts, or their own again when there's none given. It throws as `changeDisplay`
    /// does.
    func changeShortcuts(_ changes: [(command: Command, shortcuts: [Shortcut]?)]) throws {
        var written: [String: Any] = [:]
        var removed: Set<String> = []
        for (command, new) in changes {
            shortcuts.change(command, to: new)
            if let changed = shortcuts.changed[command.id] {
                written[command.id] = changed.map(\.text)
            } else if isOnlyHere(command.id, in: .shortcuts) {
                // The folder may have others for it, which aren't what was asked for.
                written[command.id] = command.standardShortcuts.map(\.text)
            } else {
                removed.insert(command.id)
            }
        }
        onShortcutsChange?()
        try kept.change(written, removing: removed, in: .shortcuts)
        synchronize()
    }

    func isOnlyHere(_ name: String, in file: SettingsFile) -> Bool {
        kept.isOnlyHere(name, in: file)
    }

    /// Gives settings a value of their own on this device, which starts as what they are now, or has them follow the
    /// folder again.
    func setOnlyHere(_ isOnlyHere: Bool, _ names: [String], in file: SettingsFile) throws {
        let own = names.map { ($0, isOnlyHere ? currentValue(of: $0, in: file) : nil) }
        defer { useKept() }
        try kept.setOwn(Dictionary(uniqueKeysWithValues: own), in: file)
    }

    private func currentValue(of name: String, in file: SettingsFile) -> Any? {
        switch file {
        case .settings: display.values[name]
        case .shortcuts: Command.withID(name).map { shortcuts.of($0).map(\.text) }
        }
    }

    private func useKept() {
        let newDisplay = DisplaySettings(kept.now(.settings))
        if newDisplay != display {
            display = newDisplay
            onDisplayChange?()
        }
        let newShortcuts = ShortcutSettings(kept.now(.shortcuts))
        if newShortcuts.changed != shortcuts.changed {
            shortcuts = newShortcuts
            onShortcutsChange?()
        }
    }

    // MARK: Following the folder

    /// Gives the folder what was changed here, and takes what was changed elsewhere.
    func synchronize() {
        guard synchronizing == nil, !isChoosing else {
            isDueAgain = true
            return
        }
        isDueAgain = false
        let (folder, waiting) = (folder, kept.waiting)
        synchronizing = Task {
            let found = await folder.synchronize(waiting)
            synchronizing = nil
            take(found)
            if isDueAgain {
                synchronize()
            }
        }
    }

    /// Waits until nothing is on its way to the folder or from it.
    func settled() async {
        while let synchronizing {
            await synchronizing.value
        }
    }

    private func take(_ found: SettingsFolder.Found) {
        self.found = found
        kept.take(found, isShared: folder.isShared)
        useKept()
        if found.hasOtherFiles {
            onFilesChange?()
        }
    }

    // MARK: Choosing the folder

    /// Whether this device has anything that another folder's settings would take the place of.
    var hasSettings: Bool {
        kept.hasSettings
    }

    func look(in url: URL) async throws -> SettingsFolderContents {
        let mine = try kept.written(includingOwn: false)
        let copy = kept.copy
        return try await Self.folder(at: url, home, copy, downloaded).onQueue {
            try SettingsFolderContents(of: url, comparedWith: mine, andFilesIn: copy)
        }
    }

    /// Uses another folder from now on, or only this device's own when there's none. It takes these settings along
    /// when `bringingThese`, and otherwise uses the ones that are there.
    func use(_ url: URL?, bringingThese: Bool) async throws {
        isChoosing = true
        defer {
            isChoosing = false
            synchronize()
        }
        await settled()
        // It's looked at again, since what's there can have changed while someone was asked.
        if let url {
            _ = try await look(in: url)
        }
        let new = Self.folder(at: url, home, kept.copy, downloaded)
        if bringingThese {
            let files = try kept.written(includingOwn: url == nil)
            let copy = kept.copy
            try await new.onQueue { try new.fill(with: files, andFilesFrom: copy) }
        }
        let found = await new.synchronize([:])
        if let problem = found.problem {
            throw UnusableFolder(problem: problem)
        }
        folder = new
        self.found = found
        defer {
            useKept()
            watch()
            if found.hasOtherFiles {
                onFilesChange?()
            }
        }
        try kept.startAgain(with: found, in: url)
    }
}
#endif
