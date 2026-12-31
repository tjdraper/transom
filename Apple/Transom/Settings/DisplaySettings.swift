#if os(macOS)
/// How files look in every editor.
struct DisplaySettings: Equatable {
    /// What's on or off, by its name in the settings file.
    enum Option: String, CaseIterable {
        case wrapLines, lineNumbers, breadcrumbs, currentLine, indentGuides, ruler

        var isOnAtFirst: Bool {
            self != .wrapLines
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
    private static let invisiblesName = "invisibles"
    private static let rulerColumnName = "rulerColumn"
    private static let widestRuler = 1000

    /// A value that's missing, or isn't one, is as it is at first.
    init(_ values: [String: Any]) {
        for option in Option.allCases {
            self[option] = values[option.rawValue] as? Bool ?? option.isOnAtFirst
        }
        invisibles = (values[Self.invisiblesName] as? String).flatMap(Invisibles.init) ?? invisibles
        if let column = values[Self.rulerColumnName] as? Int, (1 ... Self.widestRuler).contains(column) {
            rulerColumn = column
        }
        fonts = FontSettings(values)
        themes = ThemeChoice(values)
    }

    /// What has to be written for these to come back, when they were `before`.
    func changes(since before: DisplaySettings) -> [String: Any] {
        var changes: [String: Any] = [:]
        for option in Option.allCases where self[option] != before[option] {
            changes[option.rawValue] = self[option]
        }
        if invisibles != before.invisibles {
            changes[Self.invisiblesName] = invisibles.rawValue
        }
        if rulerColumn != before.rulerColumn {
            changes[Self.rulerColumnName] = rulerColumn
        }
        return changes
            .merging(fonts.changes(since: before.fonts)) { $1 }
            .merging(themes.changes(since: before.themes)) { $1 }
    }
}
#endif
