#if os(macOS)
/// The files looked at in a project's windows since it was opened here, the latest first. The runner knows of the
/// ones before.
struct RecentFiles {
    private static let most = 100

    private(set) var paths: [String] = []

    mutating func add(_ path: String) {
        guard paths.first != path else {
            return
        }
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        paths = Array(paths.prefix(Self.most))
    }

    mutating func moved(_ source: String, to destination: String) {
        paths = paths.map { $0.moved(from: source, to: destination) ?? $0 }
    }

    mutating func remove(_ path: String) {
        paths.removeAll { $0 == path || $0.isInside(path) }
    }
}
#endif
