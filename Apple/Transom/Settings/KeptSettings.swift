#if os(macOS)
import Foundation
import os

/// What's kept on this device of its settings: a copy of what the folder has, and what's only here.
struct KeptSettings {
    private static let logger = Logger(subsystem: "transom.app", category: "settings")

    /// The copy, which also has the themes and fonts to use.
    let copy: URL
    private(set) var device: ThisDevice
    private var values: [SettingsFile: SettingsValues] = [:]

    init(home: URL) {
        copy = home.appending(path: "Settings in use")
        let deviceFile = home.appending(path: "this-device.json")
        do {
            device = try ThisDevice(url: deviceFile)
        } catch {
            device = ThisDevice(startingAgainAt: deviceFile)
            Self.logger.error("what this device keeps of its settings can't be read")
        }
        for file in SettingsFile.allCases {
            let data = try? Data(contentsOf: copy.appending(path: file.rawValue))
            values[file] = data.flatMap { try? SettingsValues($0) }
        }
    }

    var hasSettings: Bool {
        values.values.contains { !$0.isEmpty } || !FileStamp.themesAndFonts(in: copy).isEmpty
    }

    /// The folder's, apart from those with a value of their own here.
    func now(_ file: SettingsFile) -> [String: Any] {
        (values[file]?.settings ?? [:]).merging(device.own[file] ?? [:]) { $1 }
    }

    func isOnlyHere(_ name: String, in file: SettingsFile) -> Bool {
        device.own[file]?[name] != nil
    }

    // MARK: Changing them

    mutating func change(
        _ changes: [String: Any], removing removed: Set<String> = [], in file: SettingsFile
    ) throws {
        let own = changes.filter { isOnlyHere($0.key, in: file) }
        device.own[file, default: [:]].merge(own) { $1 }
        let shared = changes.filter { own[$0.key] == nil }
        if !shared.isEmpty || !removed.isEmpty {
            values[file, default: SettingsValues()].change(shared, removing: removed)
            device.waiting[file, default: []].formUnion(removed.union(shared.keys))
        }
        // First, since a change nobody knows is waiting would be lost to the folder's older one.
        try device.save()
        try writeCopy(of: file)
    }

    /// Gives settings a value of their own, or has them follow the folder again where there's none given.
    mutating func setOwn(_ own: [String: Any?], in file: SettingsFile) throws {
        for (name, value) in own {
            device.own[file, default: [:]][name] = value
        }
        try device.save()
    }

    private func writeCopy(of file: SettingsFile) throws {
        try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
        let data = try (values[file] ?? SettingsValues()).written()
        try data.write(to: copy.appending(path: file.rawValue), options: .atomic)
    }

    // MARK: The folder

    /// What the folder doesn't have yet.
    var waiting: [SettingsFile: SettingsFolder.Waiting] {
        device.waiting.filter { !$0.value.isEmpty }.reduce(into: [:]) { waiting, next in
            if let data = try? values[next.key]?.written() {
                waiting[next.key] = SettingsFolder.Waiting(names: next.value, values: data)
            }
        }
    }

    mutating func take(_ found: SettingsFolder.Found, isShared: Bool) {
        let before = device.waiting
        for (file, state) in found.files {
            let mine = values[file] ?? SettingsValues()
            guard var new = Self.values(from: state, isShared: isShared) else {
                continue
            }
            // Those changed since the folder was asked are still to be given to it.
            let left = (device.waiting[file] ?? []).filter { mine.isNewer($0, than: new) }
            new.takeNewer(left, from: mine)
            device.waiting[file] = left
            if !new.isSame(as: mine) {
                values[file] = new
                record { try writeCopy(of: file) }
            }
        }
        if device.waiting != before {
            record { try device.save() }
        }
    }

    /// Nil to go on with the ones there are. A shared folder that has lost its file has only lost it, but one that's
    /// only here has had it taken out by someone.
    private static func values(from state: SettingsFolder.FileState, isShared: Bool) -> SettingsValues? {
        switch state {
        case let .read(data): try? SettingsValues(data)
        case .missing: isShared ? nil : SettingsValues()
        case .unreadable, .downloading, .failed: nil
        }
    }

    private func record(_ write: () throws -> Void) {
        do {
            try write()
        } catch {
            Self.logger.error("the settings' copy couldn't be written: \((error as NSError).code, privacy: .public)")
        }
    }

    /// Follows another folder, or none, and has only what was found there.
    mutating func startAgain(with found: SettingsFolder.Found, in folder: URL?) throws {
        device.folder = folder
        device.waiting = [:]
        if folder == nil {
            device.own = [:]
        }
        values = [:]
        take(found, isShared: folder != nil)
        try device.save()
        for file in SettingsFile.allCases {
            try writeCopy(of: file)
        }
    }

    /// What another folder would be given. With nothing to share, there's nothing for a value to differ from, so
    /// those of this device's own can go with the rest.
    func written(includingOwn: Bool) throws -> [SettingsFile: Data] {
        var values = values
        for (file, own) in includingOwn ? device.own : [:] {
            values[file, default: SettingsValues()].change(own)
        }
        return try values.filter { !$0.value.isEmpty }.mapValues { try $0.written() }
    }
}
#endif
