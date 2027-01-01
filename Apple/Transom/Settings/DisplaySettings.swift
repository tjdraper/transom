#if os(macOS)
import Foundation

/// How files look in every editor, and what the app does by itself.
struct DisplaySettings: Equatable {
    /// What's on or off, by its name in the settings file.
    enum Option: String, CaseIterable {
        case wrapLines, lineNumbers, breadcrumbs, tabShortcuts, currentLine, indentGuides, ruler
        /// Whether the tree always selects the file in front.
        case followOpenFile
        /// Whether a Markdown file's code and preview stay at the same part of its text.
        case scrollsTogether
        case savesAutomatically

        var isOnAtFirst: Bool {
            ![.wrapLines, .followOpenFile, .savesAutomatically].contains(self)
        }
    }

    /// When tabs, spaces, and returns are shown.
    enum Invisibles: String, CaseIterable {
        case always, selection, never
    }

    var isOn = Set(Option.allCases.filter(\.isOnAtFirst))
    var invisibles = Invisibles.selection
    /// Where the ruler is in a file whose `.editorconfig` doesn't say.
    var rulerColumn = 120
    var fonts = FontSettings()
    var themes = ThemeChoice()
    var preview = PreviewSettings()

    subscript(option: Option) -> Bool {
        get { isOn.contains(option) }
        set {
            if newValue {
                isOn.insert(option)
            } else {
                isOn.remove(option)
            }
        }
    }
}

extension DisplaySettings {
    static let invisiblesName = "invisibles"
    static let rulerColumnName = "rulerColumn"
    static let rulerColumns = 1 ... 1000

    /// A value that's missing, or isn't one, is as it is at first.
    init(_ values: [String: Any]) {
        for option in Option.allCases {
            self[option] = values[option.rawValue] as? Bool ?? option.isOnAtFirst
        }
        invisibles = (values[Self.invisiblesName] as? String).flatMap(Invisibles.init) ?? invisibles
        if let column = values[Self.rulerColumnName] as? Int, Self.rulerColumns.contains(column) {
            rulerColumn = column
        }
        fonts = FontSettings(values)
        themes = ThemeChoice(values)
        preview = PreviewSettings(values)
    }

    /// Every setting, as the file has it.
    var values: [String: Any] {
        var values: [String: Any] = [Self.invisiblesName: invisibles.rawValue, Self.rulerColumnName: rulerColumn]
        for option in Option.allCases {
            values[option.rawValue] = self[option]
        }
        return [fonts.values, themes.values, preview.values].reduce(values) { all, some in all.merging(some) { $1 } }
    }

    /// What has to be written for these to come back, when they were `before`.
    func changes(since before: DisplaySettings) -> [String: Any] {
        let old = before.values
        return values.filter { name, value in (value as? NSObject)?.isEqual(old[name]) != true }
    }
}
#endif
