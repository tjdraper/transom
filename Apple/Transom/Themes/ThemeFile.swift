#if os(macOS)
import CxxStdlib
import Foundation
import TransomCore

/// A theme as its file has it. `Themes/README.md` says what's in one.
struct ThemeFile {
    enum Appearance: String {
        case light, dark
    }

    struct Unreadable: Error {}

    /// The file's name without its ending, which is what the settings call it.
    let id: String
    let name: String
    let appearance: Appearance
    let theme: transom.Theme
    /// The names in it whose values aren't colors.
    let wrong: [String]

    /// What the file leaves out is as in the base for its appearance.
    init(id: String, _ data: Data, base: (Appearance) -> transom.Theme) throws {
        guard let values = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let appearance = (values["appearance"] as? String).flatMap(Appearance.init) else {
            throw Unreadable()
        }
        var theme = base(appearance)
        var wrong: [String] = []
        // The palette first, since the others name its colors.
        for section in ["palette", "editor", "syntax"] {
            let colors = values[section] as? [String: Any] ?? [:]
            for (name, value) in colors.sorted(by: { $0.key < $1.key }) {
                let isColor = (value as? String).map { text in
                    theme.set(std.string(section), std.string(name), std.string(text))
                }
                if isColor != true {
                    wrong.append("\(section).\(name)")
                }
            }
        }
        self.id = id
        self.appearance = appearance
        self.theme = theme
        self.wrong = wrong
        name = values["name"] as? String ?? id
    }
}
#endif
