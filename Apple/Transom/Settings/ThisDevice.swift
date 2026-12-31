#if os(macOS)
import Foundation

/// The files of settings in the folder. Those of Linux's shortcuts are in a file of their own.
nonisolated enum SettingsFile: String, CaseIterable {
    case settings = "settings.json"
    case shortcuts = "shortcuts-apple.json"
}

/// What this device keeps for itself about its settings, and never puts in a folder that's shared.
struct ThisDevice {
    private static let folderName = "settingsFolder"
    private static let ownName = "onlyHere"
    private static let waitingName = "waiting"

    private let url: URL
    /// The folder that was chosen, or nil when the settings are only here.
    var folder: URL?
    /// Settings with a value of their own here, whatever the folder says.
    var own: [SettingsFile: [String: Any]] = [:]
    /// The names of settings that were changed here, and that the folder doesn't have yet.
    var waiting: [SettingsFile: Set<String>] = [:]

    init(url: URL) throws {
        self.url = url
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile {
            return
        }
        guard let values = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        folder = (values[Self.folderName] as? String).map { URL(filePath: $0, directoryHint: .isDirectory) }
        for file in SettingsFile.allCases {
            own[file] = (values[Self.ownName] as? [String: Any])?[file.rawValue] as? [String: Any]
            let names = (values[Self.waitingName] as? [String: Any])?[file.rawValue] as? [String]
            waiting[file] = names.map(Set.init)
        }
    }

    /// One that keeps nothing it was told before, for when its file can't be read.
    init(startingAgainAt url: URL) {
        self.url = url
    }

    func save() throws {
        var values: [String: Any] = [:]
        values[Self.folderName] = folder?.path(percentEncoded: false)
        values[Self.ownName] = byName(own.filter { !$0.value.isEmpty })
        values[Self.waitingName] = byName(waiting.filter { !$0.value.isEmpty }.mapValues { $0.sorted() })
        let data = try JSONSerialization.data(
            withJSONObject: values, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }

    private func byName(_ values: [SettingsFile: some Any]) -> [String: Any]? {
        values.isEmpty ? nil : Dictionary(uniqueKeysWithValues: values.map { ($0.rawValue, $1) })
    }
}
#endif
