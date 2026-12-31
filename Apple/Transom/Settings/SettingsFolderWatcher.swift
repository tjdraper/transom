#if os(macOS)
import AppKit
import CoreServices

/// Says when anything in the settings folder changes, or when the folder itself comes or goes.
final class SettingsFolderWatcher {
    private let folder: URL
    private let onChange: @MainActor () -> Void
    private let versions: VersionWatcher
    private var stream: FSEventStreamRef?
    private var mounting: Task<Void, Never>?

    init(folder: URL, onChange: @escaping @MainActor () -> Void) {
        self.folder = folder
        self.onChange = onChange
        versions = VersionWatcher(folder: folder) {
            Task { @MainActor in onChange() }
        }
        NSFileCoordinator.addFilePresenter(versions)
        start()
        // A stream for a disk that was away says nothing once it's back.
        mounting = Task { [weak self] in
            for await _ in NSWorkspace.shared.notificationCenter.notifications(named: NSWorkspace.didMountNotification)
                .map({ _ in () }) {
                self?.start()
                self?.onChange()
            }
        }
    }

    isolated deinit {
        mounting?.cancel()
        NSFileCoordinator.removeFilePresenter(versions)
        stop()
    }

    private func start() {
        stop()
        var context = FSEventStreamContext(
            version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil,
            copyDescription: nil
        )
        let changed: FSEventStreamCallback = { _, info, count, _, flags, _ in
            guard let info else {
                return
            }
            let watcher = Unmanaged<SettingsFolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let hasMoved = (0 ..< count).contains { index in
                flags[index] & FSEventStreamEventFlags(kFSEventStreamEventFlagRootChanged) != 0
            }
            // The stream is given the main queue below.
            MainActor.assumeIsolated { watcher.changed(hasMoved: hasMoved) }
        }
        let paths = [folder.resolvingSymlinksInPath().path(percentEncoded: false)] as CFArray
        stream = FSEventStreamCreate(
            nil, changed, &context, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot)
        )
        if let stream {
            FSEventStreamSetDispatchQueue(stream, .main)
            FSEventStreamStart(stream)
        }
    }

    private func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
    }

    private func changed(hasMoved: Bool) {
        if hasMoved {
            start()
        }
        onChange()
    }
}

/// Hears of a version that lost a conflict in iCloud, which can come without the file itself changing.
private nonisolated final class VersionWatcher: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue()
    private let onChange: @Sendable () -> Void

    init(folder: URL, onChange: @escaping @Sendable () -> Void) {
        presentedItemURL = folder
        self.onChange = onChange
    }

    func presentedSubitem(at _: URL, didGain _: NSFileVersion) {
        onChange()
    }
}
#endif
