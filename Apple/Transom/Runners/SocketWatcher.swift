#if os(macOS)
import Foundation

/// Says when this Mac's runner may have started, by watching the folder its socket appears in, so
/// nothing has to keep trying to connect.
final class SocketWatcher {
    private let socket: URL
    private let onChange: () -> Void
    private var source: (any DispatchSourceFileSystemObject)?
    private var watched: URL?

    init(socketPath: String, onChange: @escaping () -> Void) {
        socket = URL(filePath: socketPath)
        self.onChange = onChange
        watch()
    }

    isolated deinit {
        source?.cancel()
    }

    // The runner makes its folder the first time it runs, and until then the nearest one above is
    // watched for that.
    private func watch() {
        var folder = socket.deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)), folder.path != "/" {
            folder.deleteLastPathComponent()
        }
        guard folder != watched || source == nil else {
            return
        }
        source?.cancel()
        source = nil
        let descriptor = open(folder.path(percentEncoded: false), O_EVTONLY)
        guard descriptor >= 0 else {
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .delete, .rename], queue: .main
        )
        source.setEventHandler { [weak self] in
            self?.changed()
        }
        source.setCancelHandler {
            close(descriptor)
        }
        source.resume()
        self.source = source
        watched = folder
    }

    private func changed() {
        if source?.data.isDisjoint(with: [.delete, .rename]) == false {
            watched = nil
        }
        watch()
        onChange()
    }
}
#endif
