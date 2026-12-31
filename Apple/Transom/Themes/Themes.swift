#if os(macOS)
import Foundation
import Observation
import os
import TransomCore

/// Transom's own themes, and those in the settings folder's `Themes` folder.
@Observable
final class Themes {
    static let shared = Themes(folder: Settings.shared.filesInUse.appending(path: "Themes"))

    private static let logger = Logger(subsystem: "transom.app", category: "themes")

    private static let builtIn: [ThemeFile] = {
        do {
            let urls = Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: "Themes") ?? []
            let files = try urls.map { url in
                try ThemeFile(id: url.themeID, Data(contentsOf: url)) { _ in transom.Theme() }
            }
            let own = [ThemeChoice().light, ThemeChoice().dark]
            guard own.allSatisfy({ id in files.contains { $0.id == id && $0.theme.isComplete() && $0.wrong.isEmpty } })
            else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return files.sorted { $0.name < $1.name }
        } catch {
            fatalError("The app came without its themes: \(error)")
        }
    }()

    private let folder: URL
    @ObservationIgnored private var stamps: [FileStamp] = []
    private var own: [ThemeFile] = []
    /// The names of the files that aren't themes.
    private(set) var unusable: [String] = []
    @ObservationIgnored private var ready: [String: EditorTheme] = [:]

    init(folder: URL) {
        self.folder = folder
        readAgain()
    }

    /// Every theme for an appearance, with Transom's own first.
    func all(for appearance: ThemeFile.Appearance) -> [ThemeFile] {
        (Self.builtIn + own).filter { $0.appearance == appearance }
    }

    /// Those that say something is a color when it isn't.
    var partlyWrong: [ThemeFile] {
        own.filter { !$0.wrong.isEmpty }
    }

    func current(isDark: Bool) -> EditorTheme {
        let file = chosen(for: isDark ? .dark : .light)
        if let theme = ready[file.id] {
            return theme
        }
        let theme = EditorTheme(file.theme)
        ready[file.id] = theme
        return theme
    }

    /// The one in the settings, or Transom's own while that isn't here.
    func chosen(
        for appearance: ThemeFile.Appearance, _ choice: ThemeChoice = Settings.shared.display.themes
    ) -> ThemeFile {
        let choices = all(for: appearance)
        guard let chosen = choices.first(where: { $0.id == choice[appearance] })
            ?? choices.first(where: { $0.id == ThemeChoice()[appearance] }) else {
            fatalError("The app came without a \(appearance.rawValue) theme")
        }
        return chosen
    }

    /// Reads the folder, and says whether anything in it had changed.
    @discardableResult
    func readAgain() -> Bool {
        let found = (FileStamp.files(in: folder) ?? []).filter { $0.url.pathExtension.lowercased() == "json" }
        guard found != stamps else {
            return false
        }
        stamps = found
        ready = [:]
        own = []
        unusable = []
        for file in found {
            do {
                let theme = try ThemeFile(id: file.url.themeID, Data(contentsOf: file.url), base: Self.base)
                // Transom's own keep their names.
                if Self.builtIn.contains(where: { $0.id == theme.id }) {
                    unusable.append(file.url.lastPathComponent)
                } else {
                    own.append(theme)
                }
            } catch {
                unusable.append(file.url.lastPathComponent)
            }
        }
        own.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if !unusable.isEmpty {
            Self.logger.error("\(self.unusable.count, privacy: .public) themes can't be used")
        }
        return true
    }

    private static func base(for appearance: ThemeFile.Appearance) -> transom.Theme {
        let id = ThemeChoice()[appearance]
        return builtIn.first { $0.id == id }?.theme ?? transom.Theme()
    }
}

private extension URL {
    var themeID: String {
        deletingPathExtension().lastPathComponent
    }
}
#endif
