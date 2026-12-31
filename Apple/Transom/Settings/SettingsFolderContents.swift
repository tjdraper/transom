#if os(macOS)
import Foundation

/// What a folder has before it's chosen for the settings.
nonisolated struct SettingsFolderContents: Equatable {
    let hasSettings: Bool
    /// Whether using them would change nothing.
    let hasSameSettings: Bool
    /// Whether it's a folder that something else is kept in.
    let hasOtherThings: Bool

    /// Waits for files that are only in the cloud.
    init(of folder: URL, comparedWith mine: [SettingsFile: Data], andFilesIn copy: URL) throws {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))
            .filter { !$0.hasPrefix(".") }
        var theirs: [SettingsFile: SettingsValues] = [:]
        for file in SettingsFile.allCases {
            let data = try folder.appending(path: file.rawValue).resolvingSymlinksInPath().readCoordinated()
            guard let values = try? data.map(SettingsValues.init) ?? SettingsValues() else {
                throw Settings.UnusableFolder(file: file)
            }
            theirs[file] = values
        }
        hasSettings = theirs.values.contains { !$0.isEmpty }
        let isSame = try theirs.allSatisfy { file, values in
            try values.hasSameSettings(as: mine[file].map(SettingsValues.init) ?? SettingsValues())
        }
        let files = FileStamp.themesAndFonts(in: folder)
        hasSameSettings = isSame && FileStamp.themesAndFonts(in: copy).allSatisfy { mine in
            files.contains { mine.isCopy(of: $0) }
        }
        hasOtherThings = names.contains { name in
            !SettingsFolder.foldersOfFiles.contains(name) && name != SettingsFile.settings.rawValue
                && !(name.hasPrefix("shortcuts-") && name.hasSuffix(".json"))
        }
    }
}

nonisolated extension FileStamp {
    /// Each is named by its path in the settings folder.
    static func themesAndFonts(in folder: URL) -> [FileStamp] {
        SettingsFolder.foldersOfFiles.flatMap { name in
            (files(in: folder.appending(path: name)) ?? []).map { $0.inside(name) }
        }
    }
}

nonisolated extension SettingsFolder {
    /// Puts this device's settings in the folder. Themes and fonts that are only there stay. What it replaces in a
    /// shared folder goes to the Trash, where there is one.
    func fill(with files: [SettingsFile: Data], andFilesFrom copy: URL) throws {
        for name in Self.foldersOfFiles {
            try FileManager.default.createDirectory(at: url.appending(path: name), withIntermediateDirectories: true)
        }
        for file in SettingsFile.allCases {
            let place = url.appending(path: file.rawValue)
            guard try place.readIfThere() != files[file] else {
                continue
            }
            makeRoom(at: place)
            try files[file].map { data in
                try place.changeCoordinated { try data.write(to: $0, options: .atomic) }
            }
        }
        let theirs = FileStamp.themesAndFonts(in: url)
        for file in FileStamp.themesAndFonts(in: copy) where !theirs.contains(where: { $0.isCopy(of: file) }) {
            let place = url.appending(path: file.name)
            makeRoom(at: place)
            try file.url.copyWhole(to: place)
        }
    }

    private func makeRoom(at place: URL) {
        guard (try? place.checkResourceIsReachable()) == true else {
            return
        }
        if !isShared || (try? FileManager.default.trashItem(at: place, resultingItemURL: nil)) == nil {
            try? FileManager.default.removeItem(at: place)
        }
    }
}
#endif
